package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var validSSHKeyLineRe = regexp.MustCompile(`^(ssh-(ed25519|rsa|dss)|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com) `)

type InstallConfig struct {
	EmmcDev        string
	EmmcSize       string
	PartBoot       string
	PartRoot       string
	RootFS         string
	TargetSystem   string
	UbootDir       string
	KeepPartitions bool
	SSHKeys        string
	RootPassword   string
}

type StageStatus int

const (
	StagePending StageStatus = iota
	StageRunning
	StageDone
	StageSkipped
	StageFailed
)

type InstallStage struct {
	ID     string
	Title  string
	Status StageStatus
}

type StageCallback func(index int, status StageStatus)

type Backend interface {
	IsRoot() bool
	WaitNixRegistration(ctx context.Context) error
	IsRegistrationActivating() bool
	CheckStorePath(storePath string) error
	DetectClosureFS(storePath string) string
	HasBakedSSHKeys(storePath string) bool
	DetectEmmc() (string, error)
	IsBlockDevice(dev string) bool
	RootSource() string
	BlockSizeHuman(dev string) string
	HasNetwork() bool
	LoadLocalAuthorizedKeys() (keys string, fingerprints []string)
	FetchSSHKeys(ctx context.Context, url string) (keys string, fingerprints []string, err error)
	BuildStages(cfg InstallConfig) []InstallStage
	RunInstall(ctx context.Context, cfg InstallConfig, onStage StageCallback) (diskSummary string, err error)
	PowerOff() error
}

func PartitionPaths(dev string) (partBoot, partRoot string) {
	sep := ""
	base := filepath.Base(dev)
	if strings.Contains(base, "mmcblk") || strings.Contains(base, "nvme") || strings.Contains(base, "loop") {
		sep = "p"
	}
	return dev + sep + "1", dev + sep + "2"
}

func BuildDefaultStages(cfg InstallConfig) []InstallStage {
	partTitle := fmt.Sprintf("Write MBR table & preserve onboard bootloader (%s)", cfg.EmmcDev)
	if cfg.KeepPartitions {
		partTitle = fmt.Sprintf("Verify existing MBR partitions (%s, %s)", filepath.Base(cfg.PartBoot), filepath.Base(cfg.PartRoot))
	}
	fsDesc := "Btrfs zstd"
	if cfg.RootFS == "ext4" {
		fsDesc = "ext4"
	}
	return []InstallStage{
		{ID: "unmount", Title: fmt.Sprintf("Unmount active partitions on %s", cfg.EmmcDev)},
		{ID: "partition", Title: partTitle},
		{ID: "format", Title: fmt.Sprintf("Format BOOT_EMMC (FAT32) & NIXOS_ROOT (%s)", fsDesc)},
		{ID: "uboot", Title: "Install eMMC autoscript and secondary u-boot.emmc"},
		{ID: "nixos", Title: "Install NixOS system closure onto eMMC (offline)"},
		{ID: "config", Title: "Configure SSH keys, NetworkManager profiles & password"},
		{ID: "sync", Title: "Flush filesystem buffers & unmount cleanly"},
	}
}

type LiveBackend struct{}

func (LiveBackend) IsRoot() bool {
	return os.Geteuid() == 0
}

func (LiveBackend) IsRegistrationActivating() bool {
	out, err := exec.Command("systemctl", "is-active", "register-nix-paths.service").Output()
	if err != nil && len(out) == 0 {
		return false
	}
	return strings.TrimSpace(string(out)) == "activating"
}

func (b LiveBackend) WaitNixRegistration(ctx context.Context) error {
	for b.IsRegistrationActivating() {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(750 * time.Millisecond):
		}
	}
	return nil
}

func (LiveBackend) CheckStorePath(storePath string) error {
	info, err := os.Stat(storePath)
	if err != nil || !info.IsDir() {
		return fmt.Errorf("store path directory not found: %s", storePath)
	}
	cmd := exec.Command("nix-store", "--check-validity", storePath)
	if out, err := cmd.CombinedOutput(); err != nil {
		msg := strings.TrimSpace(string(out))
		if msg != "" {
			return fmt.Errorf("%s is not registered in the local Nix DB (%s)", storePath, msg)
		}
		return fmt.Errorf("%s is not registered as a valid store path in the local Nix DB", storePath)
	}
	return nil
}

func (LiveBackend) DetectClosureFS(storePath string) string {
	data, err := os.ReadFile(filepath.Join(storePath, "etc", "fstab"))
	if err != nil {
		return ""
	}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		fields := strings.Fields(line)
		if len(fields) >= 3 && fields[1] == "/" {
			if fields[2] == "btrfs" || fields[2] == "ext4" {
				return fields[2]
			}
			return ""
		}
	}
	return ""
}

func (LiveBackend) HasBakedSSHKeys(storePath string) bool {
	dir := filepath.Join(storePath, "etc", "ssh", "authorized_keys.d")
	entries, err := os.ReadDir(dir)
	if err != nil {
		return false
	}
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		data, err := os.ReadFile(filepath.Join(dir, entry.Name()))
		if err != nil {
			continue
		}
		for _, line := range strings.Split(string(data), "\n") {
			if validSSHKeyLineRe.MatchString(strings.TrimSpace(line)) {
				return true
			}
		}
	}
	return false
}

func (LiveBackend) DetectEmmc() (string, error) {
	matches, err := filepath.Glob("/sys/block/mmcblk*")
	if err != nil {
		return "", err
	}
	for _, dev := range matches {
		typeBytes, err := os.ReadFile(filepath.Join(dev, "device", "type"))
		if err != nil {
			continue
		}
		if strings.TrimSpace(string(typeBytes)) == "MMC" {
			return filepath.Join("/dev", filepath.Base(dev)), nil
		}
	}
	return "", errors.New("could not locate internal eMMC block device (pass --device /dev/mmcblkX)")
}

func (LiveBackend) IsBlockDevice(dev string) bool {
	info, err := os.Stat(dev)
	if err != nil {
		return false
	}
	mode := info.Mode()
	return (mode&os.ModeDevice) != 0 && (mode&os.ModeCharDevice) == 0
}

func (LiveBackend) RootSource() string {
	out, err := exec.Command("findmnt", "-no", "SOURCE", "/").Output()
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(out))
}

func (LiveBackend) BlockSizeHuman(dev string) string {
	out, err := exec.Command("lsblk", "-dn", "-o", "SIZE", dev).Output()
	if err != nil {
		return "?"
	}
	s := strings.Join(strings.Fields(string(out)), "")
	if s == "" {
		return "?"
	}
	return s
}

func (LiveBackend) HasNetwork() bool {
	out4, _ := exec.Command("ip", "route", "show", "default").Output()
	if len(bytes.TrimSpace(out4)) > 0 {
		return true
	}
	out6, _ := exec.Command("ip", "-6", "route", "show", "default").Output()
	return len(bytes.TrimSpace(out6)) > 0
}

func extractAndFingerprintKeys(raw string) (string, []string, error) {
	var validLines []string
	for _, line := range strings.Split(raw, "\n") {
		trimmed := strings.TrimRight(line, "\r")
		if validSSHKeyLineRe.MatchString(trimmed) {
			validLines = append(validLines, trimmed)
		}
	}
	if len(validLines) == 0 {
		return "", nil, errors.New("no valid OpenSSH public keys found")
	}
	joined := strings.Join(validLines, "\n") + "\n"

	tmp, err := os.CreateTemp("", "n1-ssh-keys-*.pub")
	if err != nil {
		return joined, nil, nil
	}
	tmpPath := tmp.Name()
	defer os.Remove(tmpPath)

	if _, err := tmp.WriteString(joined); err != nil {
		tmp.Close()
		return joined, nil, nil
	}
	tmp.Close()

	fpOut, err := exec.Command("ssh-keygen", "-lf", tmpPath).Output()
	if err != nil {
		return joined, nil, nil
	}
	var fps []string
	for _, line := range strings.Split(strings.TrimSpace(string(fpOut)), "\n") {
		line = strings.TrimSpace(line)
		if line != "" {
			fps = append(fps, line)
		}
	}
	return joined, fps, nil
}

func (LiveBackend) LoadLocalAuthorizedKeys() (string, []string) {
	data, err := os.ReadFile("/root/.ssh/authorized_keys")
	if err != nil || len(bytes.TrimSpace(data)) == 0 {
		return "", nil
	}
	keys, fps, err := extractAndFingerprintKeys(string(data))
	if err != nil {
		return "", nil
	}
	return keys, fps
}

func (b LiveBackend) FetchSSHKeys(ctx context.Context, url string) (string, []string, error) {
	url = strings.TrimSpace(url)
	if !strings.HasPrefix(url, "https://") {
		return "", nil, errors.New("URL must start with https://")
	}
	if !b.HasNetwork() {
		return "", nil, errors.New("no default network route detected — connect Ethernet or run 'nmtui' first")
	}
	cmd := exec.CommandContext(ctx, "curl", "-fsSL", "--connect-timeout", "10", "--max-time", "20", url)
	out, err := cmd.CombinedOutput()
	if err != nil {
		if errors.Is(ctx.Err(), context.Canceled) {
			return "", nil, context.Canceled
		}
		return "", nil, fmt.Errorf("failed to download keys from %s", url)
	}
	keys, fps, err := extractAndFingerprintKeys(string(out))
	if err != nil {
		return "", nil, fmt.Errorf("no valid SSH public keys found at %s", url)
	}
	return keys, fps, nil
}

func (LiveBackend) BuildStages(cfg InstallConfig) []InstallStage {
	return BuildDefaultStages(cfg)
}

func isClockSynced(ctx context.Context) bool {
	out, err := exec.CommandContext(ctx, "timedatectl", "show", "-p", "NTPSynchronized", "--value").Output()
	if err != nil {
		return false
	}
	return strings.TrimSpace(string(out)) == "yes"
}

func runCmd(ctx context.Context, name string, args ...string) error {
	cmd := exec.CommandContext(ctx, name, args...)
	out, err := cmd.CombinedOutput()
	if err != nil {
		msg := strings.TrimSpace(string(out))
		if msg != "" {
			// Keep last few lines for concise error display
			lines := strings.Split(msg, "\n")
			if len(lines) > 6 {
				lines = lines[len(lines)-6:]
			}
			return fmt.Errorf("%s %s: %w\n%s", name, strings.Join(args, " "), err, strings.Join(lines, "\n"))
		}
		return fmt.Errorf("%s %s: %w", name, strings.Join(args, " "), err)
	}
	return nil
}

func (b LiveBackend) RunInstall(ctx context.Context, cfg InstallConfig, onStage StageCallback) (string, error) {
	mntDir, err := os.MkdirTemp("", "n1-emmc-mnt.*")
	if err != nil {
		return "", fmt.Errorf("create temp mount dir: %w", err)
	}
	blFile, err := os.CreateTemp("", "n1-emmc-bootloader.*.bin")
	if err != nil {
		os.RemoveAll(mntDir)
		return "", fmt.Errorf("create bootloader backup temp file: %w", err)
	}
	blBackup := blFile.Name()
	blFile.Close()

	defer func() {
		_ = exec.Command("umount", "-R", mntDir).Run()
		_ = os.Remove(mntDir)
		_ = os.Remove(blBackup)
	}()

	fail := func(idx int, err error) (string, error) {
		if onStage != nil {
			onStage(idx, StageFailed)
		}
		return "", err
	}
	start := func(idx int) {
		if onStage != nil {
			onStage(idx, StageRunning)
		}
	}
	done := func(idx int) {
		if onStage != nil {
			onStage(idx, StageDone)
		}
	}

	// Stage 0: Unmount active partitions on target eMMC
	start(0)
	partPrefix := cfg.PartBoot[:len(cfg.PartBoot)-1]
	matches, _ := filepath.Glob(partPrefix + "*")
	for _, p := range matches {
		if p != cfg.EmmcDev && b.IsBlockDevice(p) {
			_ = exec.Command("umount", "-f", p).Run()
		}
	}
	done(0)

	// Stage 1: Partition & preserve onboard Amlogic bootloader (or verify existing partitions)
	start(1)
	if !cfg.KeepPartitions {
		if err := runCmd(ctx, "dd", "if="+cfg.EmmcDev, "of="+blBackup, "bs=1M", "count=4", "status=none"); err != nil {
			return fail(1, fmt.Errorf("back up onboard bootloader: %w", err))
		}
		st, err := os.Stat(blBackup)
		if err != nil || st.Size() != 4194304 {
			sz := int64(0)
			if st != nil {
				sz = st.Size()
			}
			return fail(1, fmt.Errorf("unexpected bootloader backup size (%d bytes, expected 4194304)", sz))
		}

		// Boot partition: start at 68 MiB (139264s), length 512 MiB + 32 KiB (1048640s -> end 1187903s)
		// so FAT32 metadata (~1040 KiB) leaves >511 MiB usable: both df -Th and lsblk report 512M.
		if err := runCmd(ctx, "parted", "-s", cfg.EmmcDev, "mklabel", "msdos"); err != nil {
			return fail(1, err)
		}
		if err := runCmd(ctx, "parted", "-s", "-a", "minimal", cfg.EmmcDev, "mkpart", "primary", "fat32", "139264s", "1187903s"); err != nil {
			return fail(1, err)
		}
		if err := runCmd(ctx, "parted", "-s", cfg.EmmcDev, "mkpart", "primary", cfg.RootFS, "800MiB", "100%"); err != nil {
			return fail(1, err)
		}

		// Restore bootloader bytes 0..443 and sectors 1..8191, preserving MBR table bytes 446..511
		if err := runCmd(ctx, "dd", "if="+blBackup, "of="+cfg.EmmcDev, "conv=fsync", "bs=1", "count=444", "status=none"); err != nil {
			return fail(1, fmt.Errorf("restore bootloader MBR header: %w", err))
		}
		if err := runCmd(ctx, "dd", "if="+blBackup, "of="+cfg.EmmcDev, "conv=fsync", "bs=512", "skip=1", "seek=1", "count=8191", "status=none"); err != nil {
			return fail(1, fmt.Errorf("restore bootloader sectors: %w", err))
		}
		_ = exec.CommandContext(ctx, "partprobe", cfg.EmmcDev).Run()
		_ = runCmd(ctx, "udevadm", "settle")
	}

	for _, p := range []string{cfg.PartBoot, cfg.PartRoot} {
		if !b.IsBlockDevice(p) {
			return fail(1, fmt.Errorf("expected partition %s not found (avoid --keep-partitions on unpartitioned/Android eMMC)", p))
		}
	}
	if cfg.KeepPartitions {
		szOut, err := exec.CommandContext(ctx, "lsblk", "-bno", "SIZE", cfg.PartBoot).Output()
		if err == nil {
			fields := strings.Fields(string(szOut))
			if len(fields) > 0 {
				if sz, parseErr := strconv.ParseInt(fields[0], 10, 64); parseErr == nil && sz < 209715200 {
					return fail(1, fmt.Errorf("existing boot partition %s is smaller than 200 MiB (%d bytes); recreate partitions without --keep-partitions", cfg.PartBoot, sz))
				}
			}
		}
	}
	done(1)

	// Stage 2: Format & mount partitions
	start(2)
	_ = exec.CommandContext(ctx, "wipefs", "-a", cfg.PartBoot).Run()
	_ = exec.CommandContext(ctx, "wipefs", "-a", cfg.PartRoot).Run()
	if err := runCmd(ctx, "mkfs.vfat", "-F", "32", "-n", "BOOT_EMMC", cfg.PartBoot); err != nil {
		return fail(2, err)
	}
	if cfg.RootFS == "ext4" {
		if err := runCmd(ctx, "mkfs.ext4", "-F", "-L", "NIXOS_ROOT", cfg.PartRoot); err != nil {
			return fail(2, err)
		}
		_ = runCmd(ctx, "udevadm", "settle")
		if err := runCmd(ctx, "mount", "-t", "ext4", "-o", "noatime", cfg.PartRoot, mntDir); err != nil {
			return fail(2, err)
		}
	} else {
		if err := runCmd(ctx, "mkfs.btrfs", "-f", "-L", "NIXOS_ROOT", cfg.PartRoot); err != nil {
			return fail(2, err)
		}
		_ = runCmd(ctx, "udevadm", "settle")
		if err := runCmd(ctx, "mount", "-t", "btrfs", "-o", "compress=zstd,noatime", cfg.PartRoot, mntDir); err != nil {
			return fail(2, err)
		}
	}
	bootMnt := filepath.Join(mntDir, "boot")
	if err := os.MkdirAll(bootMnt, 0o755); err != nil {
		return fail(2, err)
	}
	if err := runCmd(ctx, "mount", "-t", "vfat", cfg.PartBoot, bootMnt); err != nil {
		return fail(2, err)
	}
	done(2)

	// Stage 3: Install eMMC autoscript and u-boot.emmc
	start(3)
	if cfg.UbootDir == "" {
		return fail(3, errors.New("N1_UBOOT_DIR is not configured"))
	}
	if err := runCmd(ctx, "cp", "-L", filepath.Join(cfg.UbootDir, "emmc_autoscript"), filepath.Join(bootMnt, "emmc_autoscript")); err != nil {
		return fail(3, err)
	}
	if err := runCmd(ctx, "cp", "-L", filepath.Join(cfg.UbootDir, "u-boot.emmc"), filepath.Join(bootMnt, "u-boot.emmc")); err != nil {
		return fail(3, err)
	}
	done(3)

	// Stage 4: Offline nixos-install
	start(4)
	installCmd := exec.CommandContext(
		ctx,
		"nixos-install",
		"--root", mntDir,
		"--system", cfg.TargetSystem,
		"--no-root-passwd",
		"--no-channel-copy",
	)
	installCmd.Env = append(os.Environ(), "NIX_CONFIG=substituters =")
	if out, err := installCmd.CombinedOutput(); err != nil {
		msg := strings.TrimSpace(string(out))
		lines := strings.Split(msg, "\n")
		if len(lines) > 8 {
			lines = lines[len(lines)-8:]
		}
		return fail(4, fmt.Errorf("nixos-install failed: %w\n%s", err, strings.Join(lines, "\n")))
	}
	done(4)

	// Stage 5: SSH keys, NetworkManager Wi-Fi migration & local root password
	start(5)
	if strings.TrimSpace(cfg.SSHKeys) != "" {
		sshDir := filepath.Join(mntDir, "root", ".ssh")
		if err := os.MkdirAll(sshDir, 0o700); err != nil {
			return fail(5, err)
		}
		if err := os.Chmod(sshDir, 0o700); err != nil {
			return fail(5, err)
		}
		authFile := filepath.Join(sshDir, "authorized_keys")
		if err := os.WriteFile(authFile, []byte(cfg.SSHKeys), 0o600); err != nil {
			return fail(5, err)
		}
		_ = os.Chmod(authFile, 0o600)
	}

	const nmSrcDir = "/etc/NetworkManager/system-connections"
	if entries, err := os.ReadDir(nmSrcDir); err == nil && len(entries) > 0 {
		nmDstDir := filepath.Join(mntDir, "etc", "NetworkManager", "system-connections")
		if err := os.MkdirAll(nmDstDir, 0o700); err != nil {
			return fail(5, err)
		}
		_ = os.Chmod(nmDstDir, 0o700)
		for _, entry := range entries {
			if entry.IsDir() {
				continue
			}
			srcPath := filepath.Join(nmSrcDir, entry.Name())
			dstPath := filepath.Join(nmDstDir, entry.Name())
			if err := runCmd(ctx, "cp", "-a", srcPath, dstPath); err != nil {
				return fail(5, err)
			}
			_ = os.Chmod(dstPath, 0o600)
		}
	}

	if cfg.RootPassword != "" {
		chpw := exec.CommandContext(ctx, "nixos-enter", "--root", mntDir, "-c", "chpasswd")
		chpw.Stdin = strings.NewReader("root:" + cfg.RootPassword + "\n")
		if out, err := chpw.CombinedOutput(); err != nil {
			return fail(5, fmt.Errorf("configure root password: %w (%s)", err, strings.TrimSpace(string(out))))
		}
	}

	// Pre-create /var/log/journal with NOCOW (+C) on Btrfs so systemd-journal-flush
	// does not create CoW-fragmented journal files before systemd-tmpfiles-setup runs.
	if cfg.RootFS != "ext4" {
		journalDir := filepath.Join(mntDir, "var", "log", "journal")
		if err := os.MkdirAll(journalDir, 0o755); err == nil {
			_ = exec.CommandContext(ctx, "chattr", "+C", journalDir).Run()
		}
	}

	// Seed systemd-timesyncd's saved clock when the live installer has synced via NTP,
	// avoiding a large first-boot clock jump (and persistent timer stampede) on the battery-less N1.
	if isClockSynced(ctx) {
		_ = exec.CommandContext(
			ctx,
			"nixos-enter", "--root", mntDir, "-c",
			"if id -u systemd-timesync >/dev/null 2>&1; then "+
				"install -d -m 0755 -o systemd-timesync -g systemd-timesync /var/lib/systemd/timesync && "+
				"install -m 0644 -o systemd-timesync -g systemd-timesync /dev/null /var/lib/systemd/timesync/clock; "+
				"fi",
		).Run()
	}
	done(5)

	// Stage 6: Capture df -Th summary, sync & unmount cleanly
	start(6)
	dfOut, _ := exec.CommandContext(ctx, "df", "-Th", mntDir, bootMnt).Output()
	diskSummary := strings.TrimSpace(string(dfOut))
	if err := runCmd(ctx, "sync"); err != nil {
		return fail(6, err)
	}
	_ = exec.CommandContext(ctx, "umount", "-R", mntDir).Run()
	done(6)

	return diskSummary, nil
}

func (LiveBackend) PowerOff() error {
	return exec.Command("systemctl", "poweroff").Run()
}

// DryRunBackend provides a safe non-destructive adapter for --dry-run previewing and tests.
type DryRunBackend struct {
	Online       bool
	StepDuration time.Duration
	MockKeys     string
	MockFPs      []string
	FailAtStage  int
}

func NewDryRunBackend() *DryRunBackend {
	return &DryRunBackend{
		Online:       true,
		StepDuration: 180 * time.Millisecond,
		MockKeys:     "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMockKeyForPhicommN1DryRunPreview user@host\n",
		MockFPs: []string{
			"256 SHA256:Jv8J0S8RK05t2BlYEf904facGw62hvTb1n6RNkM+/As user@host (ED25519)",
		},
		FailAtStage: -1,
	}
}

func (*DryRunBackend) IsRoot() bool                                { return true }
func (*DryRunBackend) IsRegistrationActivating() bool              { return false }
func (*DryRunBackend) WaitNixRegistration(context.Context) error   { return nil }
func (*DryRunBackend) CheckStorePath(string) error                 { return nil }
func (*DryRunBackend) DetectClosureFS(string) string               { return "btrfs" }
func (*DryRunBackend) HasBakedSSHKeys(string) bool                 { return false }
func (*DryRunBackend) DetectEmmc() (string, error)                 { return "/dev/mmcblk1", nil }
func (*DryRunBackend) IsBlockDevice(string) bool                   { return true }
func (*DryRunBackend) RootSource() string                          { return "/dev/sda2" }
func (*DryRunBackend) BlockSizeHuman(string) string                { return "7.3G" }
func (d *DryRunBackend) HasNetwork() bool                          { return d.Online }
func (*DryRunBackend) LoadLocalAuthorizedKeys() (string, []string) { return "", nil }

func (d *DryRunBackend) FetchSSHKeys(ctx context.Context, url string) (string, []string, error) {
	url = strings.TrimSpace(url)
	if !strings.HasPrefix(url, "https://") {
		return "", nil, errors.New("URL must start with https://")
	}
	if !d.Online {
		return "", nil, errors.New("no default network route detected — connect Ethernet or run 'nmtui' first")
	}
	select {
	case <-ctx.Done():
		return "", nil, ctx.Err()
	case <-time.After(d.StepDuration):
	}
	return d.MockKeys, d.MockFPs, nil
}

func (*DryRunBackend) BuildStages(cfg InstallConfig) []InstallStage {
	return BuildDefaultStages(cfg)
}

func (d *DryRunBackend) RunInstall(ctx context.Context, cfg InstallConfig, onStage StageCallback) (string, error) {
	stages := BuildDefaultStages(cfg)
	for i := range stages {
		if onStage != nil {
			onStage(i, StageRunning)
		}
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case <-time.After(d.StepDuration):
		}
		if d.FailAtStage == i {
			if onStage != nil {
				onStage(i, StageFailed)
			}
			return "", fmt.Errorf("simulated dry-run error at stage %d (%s)", i+1, stages[i].ID)
		}
		if onStage != nil {
			onStage(i, StageDone)
		}
	}
	used := "732M  5.8G  12%"
	if cfg.RootFS == "ext4" {
		used = "1.2G  5.0G  20%"
	}
	summary := fmt.Sprintf(
		"Filesystem      Type   Size  Used Avail Use%% Mounted on\n"+
			"%-15s %-6s 6.5G  %s /tmp/n1-emmc-mnt (dry-run)\n"+
			"%-15s vfat   512M   98M  414M  20%% /tmp/n1-emmc-mnt/boot (dry-run)",
		cfg.PartRoot, cfg.RootFS, used, cfg.PartBoot,
	)
	return summary, nil
}

func (*DryRunBackend) PowerOff() error { return nil }
