package node

import (
	"context"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const (
	pollInterval     = 200 * time.Millisecond
	findTimeout      = 30 * time.Second
	serialHeaderSize = 4
)

type SystemDisks struct {
	sysPath string
	devPath string
}

func NewSystemDisks(sysPath, devPath string) *SystemDisks {
	return &SystemDisks{sysPath: sysPath, devPath: devPath}
}

func (d *SystemDisks) Find(ctx context.Context, serial string) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, findTimeout)
	defer cancel()
	for {
		if device := d.lookup(serial); device != "" {
			return device, nil
		}
		select {
		case <-ctx.Done():
			return "", fmt.Errorf("no disk with serial %q", serial)
		case <-time.After(pollInterval):
		}
	}
}

func (d *SystemDisks) Rescan(device string) error {
	return os.WriteFile(filepath.Join(d.sysPath, "block", filepath.Base(device), "device/rescan"), []byte("1"), 0o200)
}

func (d *SystemDisks) Size(device string) (int64, error) {
	file, err := os.Open(device)
	if err != nil {
		return 0, err
	}
	defer func() { _ = file.Close() }()
	return file.Seek(0, io.SeekEnd)
}

func (d *SystemDisks) lookup(serial string) string {
	disks, _ := filepath.Glob(filepath.Join(d.sysPath, "block/sd*"))
	for _, disk := range disks {
		page, err := os.ReadFile(filepath.Join(disk, "device/vpd_pg80"))
		if err != nil || len(page) < serialHeaderSize {
			continue
		}
		if strings.Trim(string(page[serialHeaderSize:]), " \x00") == serial {
			return filepath.Join(d.devPath, filepath.Base(disk))
		}
	}
	return ""
}
