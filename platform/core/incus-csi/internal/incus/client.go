package incus

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"path"
	"strconv"
	"sync"

	incusclient "github.com/lxc/incus/v7/client"
	"github.com/lxc/incus/v7/shared/api"
	"github.com/lxc/incus/v7/shared/units"
)

const (
	customVolume      = "custom"
	blockContent      = "block"
	sizeKey           = "size"
	sharedKey         = "security.shared"
	serialPrefix      = "incus_"
	instancesPath     = "/1.0/instances"
	maxUpdateAttempts = 5
)

var ErrNotFound = errors.New("not found")

type Options struct {
	URL               string
	Project           string
	Pool              string
	ClientCertificate string
	ClientKey         string
}

type Volume struct {
	Name      string
	SizeBytes int64
	Instances []string
}

type Client struct {
	server *incusclient.ProtocolIncus
	pool   string
	mutex  sync.Mutex
}

func Connect(options Options) (*Client, error) {
	return connect(options, &incusclient.ConnectionArgs{
		TLSClientCert: options.ClientCertificate,
		TLSClientKey:  options.ClientKey,
		SkipGetEvents: true,
	})
}

func connect(options Options, arguments *incusclient.ConnectionArgs) (*Client, error) {
	server, err := incusclient.ConnectIncus(options.URL, arguments)
	if err != nil {
		return nil, fmt.Errorf("connect to Incus: %w", err)
	}
	projectServer, ok := server.UseProject(options.Project).(*incusclient.ProtocolIncus)
	if !ok {
		return nil, errors.New("unexpected Incus client type")
	}
	return &Client{server: projectServer, pool: options.Pool}, nil
}

func (c *Client) GetVolume(ctx context.Context, name string) (Volume, error) {
	volume, _, err := c.server.WithContext(ctx).GetStoragePoolVolume(c.pool, customVolume, name)
	if err != nil {
		return Volume{}, fmt.Errorf("get volume %q: %w", name, translate(err))
	}
	sizeBytes, err := units.ParseByteSizeString(volume.Config[sizeKey])
	if err != nil {
		return Volume{}, fmt.Errorf("parse size of volume %q: %w", name, err)
	}
	return Volume{Name: name, SizeBytes: sizeBytes, Instances: instanceNames(volume.UsedBy)}, nil
}

func (c *Client) CreateVolume(ctx context.Context, name string, sizeBytes int64) error {
	volume := api.StorageVolumesPost{Name: name, Type: customVolume, ContentType: blockContent}
	volume.Config = api.ConfigMap{sizeKey: strconv.FormatInt(sizeBytes, 10), sharedKey: "false"}
	if err := c.server.WithContext(ctx).CreateStoragePoolVolume(c.pool, volume); err != nil {
		return fmt.Errorf("create volume %q: %w", name, err)
	}
	return nil
}

func (c *Client) GrowVolume(ctx context.Context, name string, sizeBytes int64) error {
	server := c.server.WithContext(ctx)
	volume, etag, err := server.GetStoragePoolVolume(c.pool, customVolume, name)
	if err != nil {
		return fmt.Errorf("get volume %q: %w", name, translate(err))
	}
	update := volume.Writable()
	update.Config[sizeKey] = strconv.FormatInt(sizeBytes, 10)
	if err := server.UpdateStoragePoolVolume(c.pool, customVolume, name, update, etag); err != nil {
		return fmt.Errorf("grow volume %q: %w", name, err)
	}
	return nil
}

func (c *Client) DeleteVolume(ctx context.Context, name string) error {
	err := translate(c.server.WithContext(ctx).DeleteStoragePoolVolume(c.pool, customVolume, name))
	if err != nil && !errors.Is(err, ErrNotFound) {
		return fmt.Errorf("delete volume %q: %w", name, err)
	}
	return nil
}

// AttachVolume returns the serial number of the disk inside the instance.
func (c *Client) AttachVolume(ctx context.Context, volumeName, instanceName string) (string, error) {
	name := deviceName(volumeName)
	err := c.updateDevices(ctx, instanceName, func(devices api.DevicesMap) bool {
		if _, attached := devices[name]; attached {
			return false
		}
		devices[name] = map[string]string{"type": "disk", "pool": c.pool, "source": volumeName}
		return true
	})
	if err != nil {
		return "", fmt.Errorf("attach volume %q to %q: %w", volumeName, instanceName, err)
	}
	return serialPrefix + name, nil
}

func (c *Client) DetachVolume(ctx context.Context, volumeName, instanceName string) error {
	name := deviceName(volumeName)
	err := c.updateDevices(ctx, instanceName, func(devices api.DevicesMap) bool {
		_, attached := devices[name]
		delete(devices, name)
		return attached
	})
	if err != nil && !errors.Is(err, ErrNotFound) {
		return fmt.Errorf("detach volume %q from %q: %w", volumeName, instanceName, err)
	}
	return nil
}

func (c *Client) updateDevices(ctx context.Context, instanceName string, change func(api.DevicesMap) bool) error {
	c.mutex.Lock()
	defer c.mutex.Unlock()

	var err error
	for range maxUpdateAttempts {
		err = c.tryUpdateDevices(ctx, instanceName, change)
		if !api.StatusErrorCheck(err, http.StatusPreconditionFailed) {
			return err
		}
	}
	return err
}

func (c *Client) tryUpdateDevices(ctx context.Context, instanceName string, change func(api.DevicesMap) bool) error {
	server := c.server.WithContext(ctx)
	instance, etag, err := server.GetInstance(instanceName)
	if err != nil {
		return translate(err)
	}
	update := instance.Writable()
	if update.Devices == nil {
		update.Devices = api.DevicesMap{}
	}
	if !change(update.Devices) {
		return nil
	}
	operation, err := server.UpdateInstance(instanceName, update, etag)
	if err != nil {
		return err
	}
	return operation.WaitContext(ctx)
}

// Incus builds the disk's QEMU name and serial from the device name: it hashes names over 25
// characters, or fails to attach the disk in older versions, and escapes hyphens.
func deviceName(volumeName string) string {
	return fmt.Sprintf("csi%.11x", sha256.Sum256([]byte(volumeName)))
}

func instanceNames(usedBy []string) []string {
	var names []string
	for _, reference := range usedBy {
		parsed, err := url.Parse(reference)
		if err == nil && path.Dir(parsed.Path) == instancesPath {
			names = append(names, path.Base(parsed.Path))
		}
	}
	return names
}

func translate(err error) error {
	if api.StatusErrorCheck(err, http.StatusNotFound) {
		return ErrNotFound
	}
	return err
}
