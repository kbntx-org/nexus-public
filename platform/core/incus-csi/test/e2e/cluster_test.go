package e2e

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"

	. "github.com/onsi/ginkgo/v2"
	. "github.com/onsi/gomega"
	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	"k8s.io/apimachinery/pkg/api/resource"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/types"
	"k8s.io/client-go/kubernetes"
	"k8s.io/client-go/kubernetes/scheme"
	"k8s.io/client-go/rest"
	"k8s.io/client-go/tools/clientcmd"
	"k8s.io/client-go/tools/remotecommand"
	"k8s.io/utils/ptr"
)

const (
	storageClassName  = "incus"
	claimName         = "data"
	containerName     = "main"
	image             = "registry.k8s.io/e2e-test-images/busybox:1.37.0-1"
	mountPath         = "/data"
	devicePath        = "/dev/data"
	controlPlaneLabel = "node-role.kubernetes.io/control-plane"
)

type cluster struct {
	client    kubernetes.Interface
	config    *rest.Config
	namespace string
}

func newCluster(ctx context.Context) *cluster {
	GinkgoHelper()
	config, err := clientcmd.BuildConfigFromFlags("", statePath("kubeconfig"))
	Expect(err).NotTo(HaveOccurred())
	client, err := kubernetes.NewForConfig(config)
	Expect(err).NotTo(HaveOccurred())
	namespace, err := client.CoreV1().Namespaces().Create(ctx, &corev1.Namespace{
		ObjectMeta: metav1.ObjectMeta{GenerateName: "incus-csi-e2e-"},
	}, metav1.CreateOptions{})
	Expect(err).NotTo(HaveOccurred())
	created := &cluster{client: client, config: config, namespace: namespace.Name}
	DeferCleanup(func(ctx SpecContext) {
		if CurrentSpecReport().Failed() {
			created.logEvents(ctx)
		}
		Expect(client.CoreV1().Namespaces().Delete(ctx, namespace.Name, metav1.DeleteOptions{})).To(Succeed())
	})
	return created
}

func (c *cluster) workers(ctx context.Context) []string {
	GinkgoHelper()
	nodes, err := c.client.CoreV1().Nodes().List(ctx, metav1.ListOptions{LabelSelector: "!" + controlPlaneLabel})
	Expect(err).NotTo(HaveOccurred())
	Expect(len(nodes.Items)).To(BeNumerically(">=", 2), "moving a volume needs two workers")
	return []string{nodes.Items[0].Name, nodes.Items[1].Name}
}

func (c *cluster) createClaim(ctx context.Context, mode corev1.PersistentVolumeMode, accessMode corev1.PersistentVolumeAccessMode) {
	GinkgoHelper()
	_, err := c.client.CoreV1().PersistentVolumeClaims(c.namespace).Create(ctx, &corev1.PersistentVolumeClaim{
		ObjectMeta: metav1.ObjectMeta{Name: claimName},
		Spec: corev1.PersistentVolumeClaimSpec{
			StorageClassName: ptr.To(storageClassName),
			VolumeMode:       &mode,
			AccessModes:      []corev1.PersistentVolumeAccessMode{accessMode},
			Resources: corev1.VolumeResourceRequirements{
				Requests: corev1.ResourceList{corev1.ResourceStorage: resource.MustParse(initialSize)},
			},
		},
	}, metav1.CreateOptions{})
	Expect(err).NotTo(HaveOccurred())
}

func (c *cluster) growClaim(ctx context.Context, size string) {
	GinkgoHelper()
	patch := fmt.Sprintf(`{"spec":{"resources":{"requests":{"storage":%q}}}}`, size)
	_, err := c.client.CoreV1().PersistentVolumeClaims(c.namespace).
		Patch(ctx, claimName, types.MergePatchType, []byte(patch), metav1.PatchOptions{})
	Expect(err).NotTo(HaveOccurred())
}

func (c *cluster) deleteClaim(ctx context.Context) {
	GinkgoHelper()
	Expect(c.client.CoreV1().PersistentVolumeClaims(c.namespace).Delete(ctx, claimName, metav1.DeleteOptions{})).To(Succeed())
}

func (c *cluster) volumeName(ctx context.Context) string {
	GinkgoHelper()
	claim, err := c.client.CoreV1().PersistentVolumeClaims(c.namespace).Get(ctx, claimName, metav1.GetOptions{})
	Expect(err).NotTo(HaveOccurred())
	return claim.Spec.VolumeName
}

func (c *cluster) createPod(ctx context.Context, name, node string, mode corev1.PersistentVolumeMode) {
	GinkgoHelper()
	container := corev1.Container{Name: containerName, Image: image, Command: []string{"sleep", "infinity"}}
	if mode == corev1.PersistentVolumeBlock {
		container.VolumeDevices = []corev1.VolumeDevice{{Name: claimName, DevicePath: devicePath}}
	} else {
		container.VolumeMounts = []corev1.VolumeMount{{Name: claimName, MountPath: mountPath}}
	}
	_, err := c.client.CoreV1().Pods(c.namespace).Create(ctx, &corev1.Pod{
		ObjectMeta: metav1.ObjectMeta{Name: name},
		Spec: corev1.PodSpec{
			NodeSelector:                  map[string]string{corev1.LabelHostname: node},
			TerminationGracePeriodSeconds: ptr.To[int64](1),
			Containers:                    []corev1.Container{container},
			Volumes: []corev1.Volume{{
				Name: claimName,
				VolumeSource: corev1.VolumeSource{
					PersistentVolumeClaim: &corev1.PersistentVolumeClaimVolumeSource{ClaimName: claimName},
				},
			}},
		},
	}, metav1.CreateOptions{})
	Expect(err).NotTo(HaveOccurred())
}

func (c *cluster) startPod(ctx context.Context, name, node string, mode corev1.PersistentVolumeMode) {
	GinkgoHelper()
	c.createPod(ctx, name, node, mode)
	Eventually(func() (corev1.PodPhase, error) {
		pod, err := c.client.CoreV1().Pods(c.namespace).Get(ctx, name, metav1.GetOptions{})
		return pod.Status.Phase, err
	}).WithContext(ctx).Should(Equal(corev1.PodRunning))
}

func (c *cluster) deletePod(ctx context.Context, name string) {
	GinkgoHelper()
	pods := c.client.CoreV1().Pods(c.namespace)
	Expect(pods.Delete(ctx, name, metav1.DeleteOptions{})).To(Succeed())
	Eventually(func() bool {
		_, err := pods.Get(ctx, name, metav1.GetOptions{})
		return apierrors.IsNotFound(err)
	}).WithContext(ctx).Should(BeTrue())
}

func (c *cluster) run(ctx context.Context, pod, command string) string {
	GinkgoHelper()
	request := c.client.CoreV1().RESTClient().Post().
		Resource("pods").Namespace(c.namespace).Name(pod).SubResource("exec").
		VersionedParams(&corev1.PodExecOptions{
			Container: containerName,
			Command:   []string{"sh", "-c", command},
			Stdout:    true,
			Stderr:    true,
		}, scheme.ParameterCodec)
	executor, err := remotecommand.NewSPDYExecutor(c.config, "POST", request.URL())
	Expect(err).NotTo(HaveOccurred())
	var output, errorOutput bytes.Buffer
	err = executor.StreamWithContext(ctx, remotecommand.StreamOptions{Stdout: &output, Stderr: &errorOutput})
	Expect(err).NotTo(HaveOccurred(), errorOutput.String())
	return strings.TrimSpace(output.String())
}

func (c *cluster) runNumber(ctx context.Context, pod, command string) int64 {
	GinkgoHelper()
	number, err := strconv.ParseInt(c.run(ctx, pod, command), 10, 64)
	Expect(err).NotTo(HaveOccurred())
	return number
}

type volumeStats struct {
	CapacityBytes int64 `json:"capacityBytes"`
	UsedBytes     int64 `json:"usedBytes"`
}

func (c *cluster) volumeStats(ctx context.Context, node string) (volumeStats, error) {
	content, err := c.client.CoreV1().RESTClient().Get().
		Resource("nodes").Name(node).SubResource("proxy", "stats", "summary").DoRaw(ctx)
	if err != nil {
		return volumeStats{}, err
	}
	var summary struct {
		Pods []struct {
			Volumes []struct {
				volumeStats
				Claim *struct {
					Namespace string `json:"namespace"`
				} `json:"pvcRef"`
			} `json:"volume"`
		} `json:"pods"`
	}
	if err := json.Unmarshal(content, &summary); err != nil {
		return volumeStats{}, err
	}
	for _, pod := range summary.Pods {
		for _, volume := range pod.Volumes {
			if volume.Claim != nil && volume.Claim.Namespace == c.namespace {
				return volume.volumeStats, nil
			}
		}
	}
	return volumeStats{}, nil
}

func (c *cluster) eventMessages(ctx context.Context, reason string) ([]string, error) {
	events, err := c.client.CoreV1().Events(c.namespace).List(ctx, metav1.ListOptions{FieldSelector: "reason=" + reason})
	if err != nil {
		return nil, err
	}
	var messages []string
	for _, event := range events.Items {
		messages = append(messages, event.Message)
	}
	return messages, nil
}

func (c *cluster) logEvents(ctx context.Context) {
	events, err := c.client.CoreV1().Events(c.namespace).List(ctx, metav1.ListOptions{})
	if err != nil {
		GinkgoWriter.Println(err)
		return
	}
	for _, event := range events.Items {
		GinkgoWriter.Printf("%s %s/%s: %s\n", event.Reason, event.InvolvedObject.Kind, event.InvolvedObject.Name, event.Message)
	}
}
