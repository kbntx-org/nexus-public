package e2e

import (
	"context"
	"errors"
	"os"
	"path/filepath"

	. "github.com/onsi/ginkgo/v2"
	. "github.com/onsi/gomega"

	"github.com/kbntx-org/nexus/platform/core/incus-csi/internal/incus"
)

func connectIncus() *incus.Client {
	GinkgoHelper()
	client, err := incus.Connect(incus.Options{
		URL:               os.Getenv("INCUS_URL"),
		Project:           os.Getenv("INCUS_PROJECT"),
		Pool:              os.Getenv("INCUS_POOL"),
		ClientCertificate: readState("client.crt"),
		ClientKey:         readState("client.key"),
	})
	Expect(err).NotTo(HaveOccurred())
	return client
}

func attachedInstances(ctx context.Context, volumeName string) []string {
	GinkgoHelper()
	volume, err := connectIncus().GetVolume(ctx, volumeName)
	Expect(err).NotTo(HaveOccurred())
	return volume.Instances
}

func volumeExists(ctx context.Context, volumeName string) (bool, error) {
	_, err := connectIncus().GetVolume(ctx, volumeName)
	if errors.Is(err, incus.ErrNotFound) {
		return false, nil
	}
	return true, err
}

func statePath(name string) string {
	return filepath.Join(os.Getenv("STATE_DIRECTORY"), name)
}

func readState(name string) string {
	GinkgoHelper()
	content, err := os.ReadFile(statePath(name))
	Expect(err).NotTo(HaveOccurred())
	return string(content)
}
