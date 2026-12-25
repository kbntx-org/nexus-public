package incus

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	incusclient "github.com/lxc/incus/v7/client"
	"github.com/lxc/incus/v7/shared/api"
)

const (
	testProject  = "nexus"
	testPool     = "local"
	testInstance = "worker"
	testVolume   = "pvc-1"
)

type fakeIncus struct {
	t         *testing.T
	devices   api.DevicesMap
	conflicts int
	updates   int
}

func (f *fakeIncus) ServeHTTP(writer http.ResponseWriter, request *http.Request) {
	if request.URL.Path != "/1.0" && request.URL.Query().Get("project") != testProject {
		f.t.Errorf("%s %s has no project", request.Method, request.URL)
	}
	switch request.Method + " " + request.URL.Path {
	case "GET /1.0":
		f.reply(writer, http.StatusOK, api.Server{ServerUntrusted: api.ServerUntrusted{APIExtensions: []string{"storage"}}})
	case "GET /1.0/instances/" + testInstance:
		writer.Header().Set("ETag", "current")
		f.reply(writer, http.StatusOK, api.Instance{Name: testInstance, InstancePut: api.InstancePut{Devices: f.devices}})
	case "PUT /1.0/instances/" + testInstance:
		f.updates++
		if request.Header.Get("If-Match") != "current" {
			f.t.Error("update has no ETag")
		}
		if f.conflicts > 0 {
			f.conflicts--
			f.devices["added-meanwhile"] = map[string]string{"type": "disk"}
			f.fail(writer, http.StatusPreconditionFailed)
			return
		}
		var update api.InstancePut
		if err := json.NewDecoder(request.Body).Decode(&update); err != nil {
			f.t.Error(err)
		}
		f.devices = update.Devices
		writer.WriteHeader(http.StatusAccepted)
		metadata, _ := json.Marshal(api.Operation{ID: "1", StatusCode: api.Running})
		json.NewEncoder(writer).Encode(api.ResponseRaw{Type: api.AsyncResponse, StatusCode: int(api.OperationCreated), Operation: "/1.0/operations/1", Metadata: json.RawMessage(metadata)})
	case "GET /1.0/operations/1/wait":
		f.reply(writer, http.StatusOK, api.Operation{ID: "1", StatusCode: api.Success})
	case "GET /1.0/storage-pools/local/volumes/custom/" + testVolume:
		f.reply(writer, http.StatusOK, api.StorageVolume{
			Name:             testVolume,
			UsedBy:           []string{"/1.0/instances/worker?project=nexus", "/1.0/profiles/default"},
			StorageVolumePut: api.StorageVolumePut{Config: api.ConfigMap{"size": "10GiB"}},
		})
	default:
		f.fail(writer, http.StatusNotFound)
	}
}

func (f *fakeIncus) reply(writer http.ResponseWriter, code int, metadata any) {
	writer.WriteHeader(code)
	json.NewEncoder(writer).Encode(map[string]any{"type": "sync", "status_code": code, "metadata": metadata})
}

func (f *fakeIncus) fail(writer http.ResponseWriter, code int) {
	writer.WriteHeader(code)
	json.NewEncoder(writer).Encode(map[string]any{"type": "error", "error_code": code, "error": http.StatusText(code)})
}

func newTestClient(t *testing.T, fake *fakeIncus) *Client {
	fake.t = t
	server := httptest.NewTLSServer(fake)
	t.Cleanup(server.Close)
	client, err := connect(
		Options{URL: server.URL, Project: testProject, Pool: testPool},
		&incusclient.ConnectionArgs{InsecureSkipVerify: true, SkipGetEvents: true},
	)
	if err != nil {
		t.Fatal(err)
	}
	return client
}

func TestAttachKeepsDevicesAddedMeanwhile(t *testing.T) {
	fake := &fakeIncus{devices: api.DevicesMap{"root": {"type": "disk", "path": "/"}}, conflicts: 1}
	client := newTestClient(t, fake)

	serial, err := client.AttachVolume(t.Context(), testVolume, testInstance)
	if err != nil {
		t.Fatal(err)
	}
	name := strings.TrimPrefix(serial, serialPrefix)
	expected := api.DevicesMap{
		"root":            {"type": "disk", "path": "/"},
		"added-meanwhile": {"type": "disk"},
		name:              {"type": "disk", "pool": testPool, "source": testVolume},
	}
	if !reflect.DeepEqual(fake.devices, expected) {
		t.Errorf("devices are %v, expected %v", fake.devices, expected)
	}
}

func TestAttachAndDetachAreIdempotent(t *testing.T) {
	fake := &fakeIncus{devices: api.DevicesMap{"root": {"type": "disk", "path": "/"}}}
	client := newTestClient(t, fake)

	for range 2 {
		if _, err := client.AttachVolume(t.Context(), testVolume, testInstance); err != nil {
			t.Fatal(err)
		}
	}
	for range 2 {
		if err := client.DetachVolume(t.Context(), testVolume, testInstance); err != nil {
			t.Fatal(err)
		}
	}
	if fake.updates != 2 {
		t.Errorf("instance was updated %d times, expected 2", fake.updates)
	}
	if _, found := fake.devices["root"]; !found || len(fake.devices) != 1 {
		t.Errorf("devices are %v, expected only root", fake.devices)
	}
}

func TestDetachFromMissingInstance(t *testing.T) {
	client := newTestClient(t, &fakeIncus{})
	if err := client.DetachVolume(t.Context(), testVolume, "gone"); err != nil {
		t.Error(err)
	}
}

func TestGetVolume(t *testing.T) {
	client := newTestClient(t, &fakeIncus{})
	volume, err := client.GetVolume(t.Context(), testVolume)
	if err != nil {
		t.Fatal(err)
	}
	expected := Volume{Name: testVolume, SizeBytes: 10 << 30, Instances: []string{testInstance}}
	if !reflect.DeepEqual(volume, expected) {
		t.Errorf("volume is %+v, expected %+v", volume, expected)
	}
}

func TestDeviceNameSurvivesIncusEncoding(t *testing.T) {
	name := deviceName("pvc-11111111-2222-3333-4444-555555555555")
	if len(name) > 25 || strings.ContainsAny(name, "-/") {
		t.Errorf("Incus would change device name %q", name)
	}
}
