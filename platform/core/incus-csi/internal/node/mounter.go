package node

import (
	"errors"
	"os"

	"golang.org/x/sys/unix"
	"k8s.io/mount-utils"
	"k8s.io/utils/exec"
)

const filesystem = "ext4"

type SystemMounter struct {
	mounter *mount.SafeFormatAndMount
	resizer *mount.ResizeFs
}

func NewSystemMounter() *SystemMounter {
	executor := exec.New()
	return &SystemMounter{
		mounter: mount.NewSafeFormatAndMount(mount.New(""), executor),
		resizer: mount.NewResizeFs(executor),
	}
}

func (m *SystemMounter) IsMounted(path string) (bool, error) {
	mounted, err := m.mounter.IsMountPoint(path)
	if errors.Is(err, os.ErrNotExist) {
		return false, nil
	}
	return mounted, err
}

func (m *SystemMounter) FormatAndMount(device, target string, options []string) error {
	return m.mounter.FormatAndMount(device, target, filesystem, options)
}

func (m *SystemMounter) BindMount(source, target string, readOnly bool) error {
	options := []string{"bind"}
	if readOnly {
		options = append(options, "ro")
	}
	return m.mounter.Mount(source, target, "", options)
}

func (m *SystemMounter) Unmount(path string) error {
	return mount.CleanupMountPoint(path, m.mounter, true)
}

func (m *SystemMounter) Device(path string) (string, error) {
	device, _, err := mount.GetDeviceNameFromMount(m.mounter, path)
	return device, err
}

func (m *SystemMounter) Usage(path string) (FilesystemUsage, error) {
	var stats unix.Statfs_t
	if err := unix.Statfs(path, &stats); err != nil {
		return FilesystemUsage{}, err
	}
	return FilesystemUsage{
		TotalBytes:      int64(stats.Blocks) * stats.Bsize,
		UsedBytes:       int64(stats.Blocks-stats.Bfree) * stats.Bsize,
		AvailableBytes:  int64(stats.Bavail) * stats.Bsize,
		TotalInodes:     int64(stats.Files),
		UsedInodes:      int64(stats.Files - stats.Ffree),
		AvailableInodes: int64(stats.Ffree),
	}, nil
}

func (m *SystemMounter) Grow(device, path string) error {
	_, err := m.resizer.Resize(device, path)
	return err
}
