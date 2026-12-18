package main

// The JAM on USB. Its interface 0 is HID, with an interrupt endpoint each way. The MPC's kernel
// has no hidraw (checked on the MPC Live III, 6.18: CONFIG_HIDRAW, CONFIG_UHID and
// CONFIG_USB_HIDDEV are all off), so the generic HID driver takes the interface and nobody can
// read it. This program takes it from that driver and reads and writes the endpoints itself,
// through the kernel's usbfs (/dev/bus/usb/BBB/DDD), as the Push 2's helper does for its display
// (controllers/push-2/helper/usb_linux.go). It needs no libusb and no C library.
//
// When it lets the JAM go, the generic HID driver is given it back.

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"unsafe"
)

const (
	// ioctl numbers from <linux/usbdevice_fs.h>, for 64-bit Linux.
	usbdevfsBulk             = 0xC0185502 // _IOWR('U', 2, struct usbdevfs_bulktransfer); interrupt endpoints too
	usbdevfsReleaseInterface = 0x80045510 // _IOR('U', 16, unsigned int)
	usbdevfsIoctl            = 0xC0105512 // _IOWR('U', 18, struct usbdevfs_ioctl)
	usbdevfsConnect          = 0x5517     // _IO('U', 23), through usbdevfsIoctl
	usbdevfsDisconnectClaim  = 0x8108551B // _IOR('U', 27, struct usbdevfs_disconnect_claim)

	readTimeoutMs  = 500
	writeTimeoutMs = 100
	maxPacket      = 64
)

type bulkTransfer struct {
	endpoint uint32
	length   uint32
	timeout  uint32
	_        uint32
	data     unsafe.Pointer
}

type disconnectClaim struct {
	iface  uint32
	flags  uint32
	driver [256]byte
}

type usbIoctl struct {
	iface int32
	code  int32
	data  unsafe.Pointer
}

type usbJam struct {
	file    *os.File
	path    string
	in, out uint32 // the endpoints
	driver  string // the driver that had the interface, given it back at close
	sysfs   string
}

// findJam returns the sysfs folder of the first JAM on the bus, or "".
func findJam() string {
	devices, _ := filepath.Glob("/sys/bus/usb/devices/*/idVendor")
	for _, vendorFile := range devices {
		dir := filepath.Dir(vendorFile)
		if readTrimmed(vendorFile) == jamVendor && readTrimmed(filepath.Join(dir, "idProduct")) == jamProduct {
			return dir
		}
	}
	return ""
}

func readTrimmed(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

// endpoints finds the HID interface's interrupt endpoints in sysfs (0x81 and 0x01 on the JAMs
// seen so far; one driver reads 0x84, so they are not taken on trust).
func endpoints(dir string) (in, out uint32, err error) {
	ifaces, _ := filepath.Glob(dir + "/" + filepath.Base(dir) + ":*." + strconv.Itoa(jamIface))
	if len(ifaces) == 0 {
		return 0, 0, fmt.Errorf("%s: no interface %d", dir, jamIface)
	}
	eps, _ := filepath.Glob(ifaces[0] + "/ep_*")
	for _, ep := range eps {
		if readTrimmed(ep+"/type") != "Interrupt" {
			continue
		}
		n, err := strconv.ParseUint(strings.TrimPrefix(filepath.Base(ep), "ep_"), 16, 8)
		if err != nil {
			continue
		}
		if readTrimmed(ep+"/direction") == "in" {
			in = uint32(n)
		} else {
			out = uint32(n)
		}
	}
	if in == 0 || out == 0 {
		return 0, 0, fmt.Errorf("%s: interface %d has no interrupt endpoint each way", ifaces[0], jamIface)
	}
	return in, out, nil
}

// interfaceDriver is the name of the driver that has the HID interface, or "".
func interfaceDriver(dir string) string {
	ifaces, _ := filepath.Glob(dir + "/" + filepath.Base(dir) + ":*." + strconv.Itoa(jamIface))
	if len(ifaces) == 0 {
		return ""
	}
	link, err := os.Readlink(ifaces[0] + "/driver")
	if err != nil {
		return ""
	}
	return filepath.Base(link)
}

func openJam(dir string) (jamDevice, error) {
	bus, err1 := strconv.Atoi(readTrimmed(filepath.Join(dir, "busnum")))
	dev, err2 := strconv.Atoi(readTrimmed(filepath.Join(dir, "devnum")))
	if err1 != nil || err2 != nil {
		return nil, fmt.Errorf("%s: no bus and device number", dir)
	}
	in, out, err := endpoints(dir)
	if err != nil {
		return nil, err
	}
	path := fmt.Sprintf("/dev/bus/usb/%03d/%03d", bus, dev)
	file, err := os.OpenFile(path, os.O_RDWR, 0)
	if err != nil {
		return nil, err
	}
	j := &usbJam{file: file, path: path, in: in, out: out, driver: interfaceDriver(dir), sysfs: dir}
	// Take the interface from whichever driver has it (flags 0: any driver).
	claim := disconnectClaim{iface: jamIface}
	if _, _, errno := syscall.Syscall(syscall.SYS_IOCTL, file.Fd(), usbdevfsDisconnectClaim, uintptr(unsafe.Pointer(&claim))); errno != 0 {
		file.Close()
		return nil, fmt.Errorf("taking interface %d of %s from %q: %v", jamIface, path, j.driver, errno)
	}
	return j, nil
}

func (j *usbJam) String() string {
	return fmt.Sprintf("JAM at %s (endpoints %02x in, %02x out; taken from %q)", j.path, j.in, j.out, j.driver)
}

func (j *usbJam) transfer(endpoint uint32, buf []byte, timeout uint32) (int, error) {
	t := bulkTransfer{endpoint: endpoint, length: uint32(len(buf)), timeout: timeout, data: unsafe.Pointer(&buf[0])}
	for {
		n, _, errno := syscall.Syscall(syscall.SYS_IOCTL, j.file.Fd(), usbdevfsBulk, uintptr(unsafe.Pointer(&t)))
		runtime.KeepAlive(buf)
		switch errno {
		case 0:
			return int(n), nil
		case syscall.EINTR:
			continue
		case syscall.ENODEV, syscall.ESHUTDOWN, syscall.EPROTO, syscall.EPIPE:
			return 0, fmt.Errorf("%w (%v)", errGone, errno)
		default:
			return 0, errno
		}
	}
}

func (j *usbJam) read() ([]byte, error) {
	buf := make([]byte, maxPacket)
	n, err := j.transfer(j.in, buf, readTimeoutMs)
	if errors.Is(err, syscall.ETIMEDOUT) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return buf[:n], nil
}

func (j *usbJam) write(report []byte) error {
	n, err := j.transfer(j.out, report, writeTimeoutMs)
	if err == nil && n != len(report) {
		err = fmt.Errorf("short write: %d of %d bytes", n, len(report))
	}
	return err
}

// close lets the interface go and gives it back to the driver that had it.
func (j *usbJam) close() {
	iface := uint32(jamIface)
	syscall.Syscall(syscall.SYS_IOCTL, j.file.Fd(), usbdevfsReleaseInterface, uintptr(unsafe.Pointer(&iface)))
	if j.driver != "" {
		c := usbIoctl{iface: jamIface, code: usbdevfsConnect}
		syscall.Syscall(syscall.SYS_IOCTL, j.file.Fd(), usbdevfsIoctl, uintptr(unsafe.Pointer(&c)))
	}
	j.file.Close()
}
