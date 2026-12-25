package e2e

import (
	. "github.com/onsi/ginkgo/v2"
	. "github.com/onsi/gomega"
	corev1 "k8s.io/api/core/v1"
)

const (
	initialSize = "1Gi"
	grownSize   = "2Gi"

	mebibyte         = 1 << 20
	writtenBytes     = 20 * mebibyte
	minimumCapacity  = 900 * mebibyte
	minimumGrownSize = 1536 * mebibyte
)

type volumeKind struct {
	name         string
	mode         corev1.PersistentVolumeMode
	accessMode   corev1.PersistentVolumeAccessMode
	write        string
	checksum     string
	size         string
	minimumUsage int64
}

var volumeKinds = []volumeKind{
	{
		name:         "filesystem",
		mode:         corev1.PersistentVolumeFilesystem,
		accessMode:   corev1.ReadWriteOnce,
		write:        "dd if=/dev/urandom of=/data/file bs=1M count=20 && sync",
		checksum:     "sha256sum < /data/file",
		size:         "echo $(($(stat -f -c '%b * %S' /data)))",
		minimumUsage: writtenBytes,
	},
	{
		name:         "block",
		mode:         corev1.PersistentVolumeBlock,
		accessMode:   corev1.ReadWriteOncePod,
		write:        "dd if=/dev/urandom of=/dev/data bs=1M count=20 conv=fsync",
		checksum:     "dd if=/dev/data bs=1M count=20 2> /dev/null | sha256sum",
		size:         "blockdev --getsize64 /dev/data",
		minimumUsage: 0,
	},
}

var _ = Describe("Volume", func() {
	var test *cluster
	var nodes []string

	BeforeEach(func(ctx SpecContext) {
		test = newCluster(ctx)
		nodes = test.workers(ctx)
	})

	for _, kind := range volumeKinds {
		Context(kind.name, func() {
			var volume, checksum string

			BeforeEach(func(ctx SpecContext) {
				test.createClaim(ctx, kind.mode, kind.accessMode)
				test.startPod(ctx, "first", nodes[0], kind.mode)
				test.run(ctx, "first", kind.write)
				volume = test.volumeName(ctx)
				checksum = test.run(ctx, "first", kind.checksum)
			})

			It("keeps its data when it moves to another node", func(ctx SpecContext) {
				Expect(attachedInstances(ctx, volume)).To(ConsistOf(nodes[0]))

				test.deletePod(ctx, "first")
				test.startPod(ctx, "second", nodes[1], kind.mode)

				Expect(attachedInstances(ctx, volume)).To(ConsistOf(nodes[1]))
				Expect(test.run(ctx, "second", kind.checksum)).To(Equal(checksum))
			})

			It("grows while a pod uses it", func(ctx SpecContext) {
				test.growClaim(ctx, grownSize)

				Eventually(func() int64 { return test.runNumber(ctx, "first", kind.size) }).
					WithContext(ctx).Should(BeNumerically(">", minimumGrownSize))
				Expect(test.run(ctx, "first", kind.checksum)).To(Equal(checksum))
			})

			It("is deleted from Incus with its claim", func(ctx SpecContext) {
				test.deletePod(ctx, "first")
				test.deleteClaim(ctx)

				Eventually(volumeExists).WithContext(ctx).WithArguments(volume).Should(BeFalse())
			})

			It("reports its usage", func(ctx SpecContext) {
				Eventually(test.volumeStats).WithContext(ctx).WithArguments(nodes[0]).Should(And(
					HaveField("CapacityBytes", BeNumerically(">", minimumCapacity)),
					HaveField("UsedBytes", BeNumerically(">=", kind.minimumUsage)),
				))
			})
		})
	}

	It("is refused when several pods could share a block volume", func(ctx SpecContext) {
		test.createClaim(ctx, corev1.PersistentVolumeBlock, corev1.ReadWriteOnce)
		test.createPod(ctx, "first", nodes[0], corev1.PersistentVolumeBlock)

		Eventually(test.eventMessages).WithContext(ctx).WithArguments("ProvisioningFailed").
			Should(ContainElement(ContainSubstring("requires the ReadWriteOncePod access mode")))
	})
})
