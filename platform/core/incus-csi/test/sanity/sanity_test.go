package sanity

import (
	"context"
	"log/slog"
	"os"
	"path/filepath"
	"testing"

	"github.com/container-storage-interface/spec/lib/go/csi"
	"github.com/kubernetes-csi/csi-test/v5/pkg/sanity"
	"github.com/onsi/ginkgo/v2"
	"github.com/onsi/gomega"

	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/controller"
	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/driver"
	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/incus"
	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/node"
)

const testNode = "worker"

type fakeStore map[string]*incus.Volume

func (f fakeStore) GetVolume(_ context.Context, name string) (incus.Volume, error) {
	volume, found := f[name]
	if !found {
		return incus.Volume{}, incus.ErrNotFound
	}
	return *volume, nil
}

func (f fakeStore) CreateVolume(_ context.Context, name string, sizeBytes int64) error {
	f[name] = &incus.Volume{Name: name, SizeBytes: sizeBytes}
	return nil
}

func (f fakeStore) GrowVolume(_ context.Context, name string, sizeBytes int64) error {
	f[name].SizeBytes = sizeBytes
	return nil
}

func (f fakeStore) DeleteVolume(_ context.Context, name string) error {
	delete(f, name)
	return nil
}

func (f fakeStore) AttachVolume(_ context.Context, volumeName, instanceName string) (string, error) {
	if instanceName != testNode {
		return "", incus.ErrNotFound
	}
	f[volumeName].Instances = []string{instanceName}
	return volumeName, nil
}

func (f fakeStore) DetachVolume(_ context.Context, volumeName, _ string) error {
	if volume, found := f[volumeName]; found {
		volume.Instances = nil
	}
	return nil
}

type fakeDisks struct{}

func (fakeDisks) Find(_ context.Context, serial string) (string, error) { return "/dev/" + serial, nil }
func (fakeDisks) Rescan(string) error                                   { return nil }

func (fakeDisks) Size(string) (int64, error) { return 1, nil }

type fakeMounter map[string]string

func (f fakeMounter) IsMounted(path string) (bool, error) {
	_, mounted := f[path]
	return mounted, nil
}

func (f fakeMounter) FormatAndMount(device, target string, _ []string) error {
	f[target] = device
	return nil
}

func (f fakeMounter) BindMount(source, target string, _ bool) error {
	f[target] = source
	return nil
}

func (f fakeMounter) Unmount(path string) error {
	delete(f, path)
	return os.RemoveAll(path)
}

func (f fakeMounter) Device(path string) (string, error) { return f[path], nil }
func (f fakeMounter) Usage(string) (node.FilesystemUsage, error) {
	return node.FilesystemUsage{}, nil
}
func (f fakeMounter) Grow(string, string) error { return nil }

func TestSanity(t *testing.T) {
	for _, accessType := range []string{"mount", "block"} {
		directory := t.TempDir()
		socketPath := filepath.Join(directory, "csi.sock")
		server := driver.NewServer(slog.New(slog.DiscardHandler))
		csi.RegisterControllerServer(server, controller.NewService(fakeStore{}))
		csi.RegisterNodeServer(server, node.NewService(testNode, fakeDisks{}, fakeMounter{}))
		go driver.Serve(t.Context(), server, socketPath)

		config := sanity.NewTestConfig()
		config.Address = "unix://" + socketPath
		config.TargetPath = filepath.Join(directory, "target")
		config.StagingPath = filepath.Join(directory, "staging")
		config.TestVolumeAccessType = accessType
		sanity.GinkgoTest(&config)
	}
	gomega.RegisterFailHandler(ginkgo.Fail)
	ginkgo.RunSpecs(t, "CSI sanity")
}
