package main

import (
	"os"
	"syscall"
	"time"
)

// accessTime is when a file was last read, as the drive keeps it (for the tests, on a Mac).
func accessTime(path string) (time.Time, error) {
	info, err := os.Stat(path)
	if err != nil {
		return time.Time{}, err
	}
	st := info.Sys().(*syscall.Stat_t)
	return time.Unix(st.Atimespec.Sec, st.Atimespec.Nsec), nil
}
