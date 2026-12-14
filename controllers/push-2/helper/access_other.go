//go:build !linux && !darwin

package main

import (
	"errors"
	"time"
)

func accessTime(path string) (time.Time, error) {
	return time.Time{}, errors.New("no access times here")
}
