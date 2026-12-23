package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"

	tea "charm.land/bubbletea/v2"
	"charm.land/lipgloss/v2"
	"github.com/charmbracelet/x/term"
)

type cliOptions struct {
	Device         string
	RootFS         string
	RootFSSet      bool
	CustomSystem   string
	SSHKeyURL      string
	KeepPartitions bool
	KeepPartSet    bool
	PlainMode      bool
	AssumeYes      bool
	DryRun         bool
}

func printUsage() {
	fmt.Print(`Usage:
  n1-install-emmc [options]

Full-screen TUI installer for NixOS (Btrfs or ext4) onto the internal
8GB eMMC of Phicomm N1, preserving the onboard Amlogic bootloader.

Options:
  --device DEV         Target eMMC block device (default: auto-detect MMC device)
  --fs TYPE            Root filesystem: btrfs (default, compress=zstd) or ext4
  --system STORE_PATH  NixOS toplevel store path to install (default: bundled emmc closure)
  --ssh-key-url URL    Fetch SSH authorized keys from an HTTPS URL
  --keep-partitions    Keep existing MBR partition table (only reformat p1/p2)
  --plain              Disable TUI and use plain text prompts
  --yes                Skip interactive prompts and confirmation
  --dry-run            Preview the full TUI wizard safely without touching disks
  -h, --help           Show this help message

Navigation (TUI):
  ↑/↓ or j/k           Move selection
  ←/→ or Tab           Switch buttons / fields
  Enter                Confirm step
  Esc                  Go back to previous step (1-3 on Confirm jumps directly)
  Ctrl+C               Abort installation

Theme customization (hex colors):
  N1_THEME_ACCENT (#EE827C)       N1_THEME_ACCENT_SOFT (#F29A94)
  N1_THEME_BG (#1B1B1D)           N1_THEME_SURFACE (#2C2C30)
  N1_THEME_TEXT (#F2F2F4)         N1_THEME_MUTED (#949499)
  N1_THEME_INFO (#C2A2E8)         N1_THEME_SUCCESS (#8BC799)
  N1_THEME_WARN (#F2C478)
`)
}

func parseArgs(args []string) (cliOptions, error) {
	opts := cliOptions{
		RootFS: "btrfs",
	}
	needArg := func(i int, flag string) (string, error) {
		if i+1 >= len(args) || strings.TrimSpace(args[i+1]) == "" {
			return "", fmt.Errorf("%s requires a value", flag)
		}
		return args[i+1], nil
	}

	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "--device":
			v, err := needArg(i, "--device")
			if err != nil {
				return opts, err
			}
			opts.Device = v
			i++
		case "--fs":
			v, err := needArg(i, "--fs")
			if err != nil {
				return opts, err
			}
			if v != "btrfs" && v != "ext4" {
				return opts, fmt.Errorf("--fs must be 'btrfs' or 'ext4' (got: %s)", v)
			}
			opts.RootFS = v
			opts.RootFSSet = true
			i++
		case "--system":
			v, err := needArg(i, "--system")
			if err != nil {
				return opts, err
			}
			opts.CustomSystem = v
			i++
		case "--ssh-key-url":
			v, err := needArg(i, "--ssh-key-url")
			if err != nil {
				return opts, err
			}
			opts.SSHKeyURL = v
			i++
		case "--keep-partitions":
			opts.KeepPartitions = true
			opts.KeepPartSet = true
		case "--plain":
			opts.PlainMode = true
		case "--yes":
			opts.AssumeYes = true
		case "--dry-run":
			opts.DryRun = true
		case "-h", "--help":
			printUsage()
			os.Exit(0)
		default:
			return opts, fmt.Errorf("unknown argument: %s", args[i])
		}
	}
	return opts, nil
}

func resolveTargetSystem(custom, rootFS, defBtrfs, defExt4 string) string {
	if custom != "" {
		return custom
	}
	if rootFS == "ext4" {
		return defExt4
	}
	return defBtrfs
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		var exitCodeErr exitErr
		if errors.As(err, &exitCodeErr) {
			os.Exit(exitCodeErr.code)
		}
		fmt.Fprintf(os.Stderr, "Error: %v\n", err)
		os.Exit(1)
	}
}

type exitErr struct {
	code int
}

func (e exitErr) Error() string { return fmt.Sprintf("exit %d", e.code) }

func run(args []string) error {
	opts, err := parseArgs(args)
	if err != nil {
		fmt.Fprintf(os.Stderr, "Error: %v\n\n", err)
		printUsage()
		return exitErr{code: 1}
	}

	var backend Backend = LiveBackend{}
	defBtrfs := strings.TrimSpace(os.Getenv("N1_DEFAULT_SYSTEM_BTRFS"))
	defExt4 := strings.TrimSpace(os.Getenv("N1_DEFAULT_SYSTEM_EXT4"))
	ubootDir := strings.TrimSpace(os.Getenv("N1_UBOOT_DIR"))

	if opts.DryRun {
		backend = NewDryRunBackend()
		if defBtrfs == "" {
			defBtrfs = "/nix/store/00000000000000000000000000000000-nixos-system-phicomm-n1-btrfs"
		}
		if defExt4 == "" {
			defExt4 = "/nix/store/00000000000000000000000000000000-nixos-system-phicomm-n1-ext4"
		}
		if ubootDir == "" {
			ubootDir = "/nix/store/00000000000000000000000000000000-phicomm-n1-uboot"
		}
	}

	if !backend.IsRoot() {
		return errors.New("n1-install-emmc must be run as root (or pass --dry-run to preview the TUI)")
	}

	rootFS := opts.RootFS
	if opts.CustomSystem != "" && !opts.RootFSSet {
		if detected := backend.DetectClosureFS(opts.CustomSystem); detected != "" {
			rootFS = detected
		}
	} else if opts.CustomSystem == "" && !opts.RootFSSet && defBtrfs == "" && defExt4 != "" {
		rootFS = "ext4"
	}

	canChooseFS := opts.CustomSystem == "" && !opts.RootFSSet && defBtrfs != "" && defExt4 != ""
	targetSystem := resolveTargetSystem(opts.CustomSystem, rootFS, defBtrfs, defExt4)
	if targetSystem == "" {
		return fmt.Errorf("target NixOS system closure not found for '%s' (pass --system /nix/store/... or use the bundled usbImage)", rootFS)
	}

	isTTY := term.IsTerminal(os.Stdin.Fd()) && term.IsTerminal(os.Stdout.Fd())
	useTUI := !opts.PlainMode && !opts.AssumeYes && isTTY

	// In plain/unattended mode, wait for Nix DB registration upfront; TUI shows an in-app spinner.
	if !useTUI {
		if backend.IsRegistrationActivating() {
			fmt.Println("==> Waiting for first-boot Nix store registration...")
			if err := backend.WaitNixRegistration(context.Background()); err != nil {
				return err
			}
		}
		if err := backend.CheckStorePath(targetSystem); err != nil {
			return fmt.Errorf("%w\nWait for boot initialization to complete or import the closure with nix-store --import", err)
		}
		if canChooseFS && backend.CheckStorePath(defExt4) != nil {
			canChooseFS = false
		}
	} else if !backend.IsRegistrationActivating() {
		if err := backend.CheckStorePath(targetSystem); err != nil {
			return fmt.Errorf("%w\nWait for boot initialization to complete or import the closure with nix-store --import", err)
		}
		if canChooseFS && backend.CheckStorePath(defExt4) != nil {
			canChooseFS = false
		}
	}

	emmcDev := opts.Device
	if emmcDev == "" {
		emmcDev, err = backend.DetectEmmc()
		if err != nil {
			_ = exec.Command("lsblk", "-d", "-o", "NAME,SIZE,TYPE,TRAN").Run()
			return err
		}
	}
	if !backend.IsBlockDevice(emmcDev) {
		return fmt.Errorf("target block device not found: %s (pass --device /dev/mmcblkX)", emmcDev)
	}

	rootSrc := backend.RootSource()
	if rootSrc != "" && strings.HasPrefix(rootSrc, emmcDev) {
		return fmt.Errorf("currently booted from %s (%s) — boot from the NixOS USB drive before running n1-install-emmc", emmcDev, rootSrc)
	}

	partBoot, partRoot := PartitionPaths(emmcDev)
	emmcSize := backend.BlockSizeHuman(emmcDev)

	preloadedKeys, preloadedFPs := backend.LoadLocalAuthorizedKeys()
	if opts.SSHKeyURL != "" {
		if !useTUI {
			fmt.Printf("==> Fetching SSH keys from %s...\n", opts.SSHKeyURL)
		}
		keys, fps, fetchErr := backend.FetchSSHKeys(context.Background(), opts.SSHKeyURL)
		if fetchErr != nil {
			return fmt.Errorf("could not load SSH keys from %s: %w", opts.SSHKeyURL, fetchErr)
		}
		preloadedKeys = keys
		preloadedFPs = fps
	}

	if useTUI {
		return runTUI(wizardParams{
			Backend:              backend,
			Theme:                LoadTheme(),
			EmmcDev:              emmcDev,
			EmmcSize:             emmcSize,
			PartBoot:             partBoot,
			PartRoot:             partRoot,
			DefaultSystemBtrfs:   defBtrfs,
			DefaultSystemExt4:    defExt4,
			CustomSystem:         opts.CustomSystem,
			UbootDir:             ubootDir,
			InitialFS:            rootFS,
			FSSet:                opts.RootFSSet,
			CanChooseFS:          canChooseFS,
			KeepPartitions:       opts.KeepPartitions,
			KeepPartitionsLocked: opts.KeepPartSet,
			PreloadedSSHKeys:     preloadedKeys,
			PreloadedSSHFPs:      preloadedFPs,
			InitialSSHURL:        opts.SSHKeyURL,
			DryRun:               opts.DryRun,
		})
	}

	return runPlain(
		backend,
		opts,
		emmcDev,
		emmcSize,
		partBoot,
		partRoot,
		rootFS,
		canChooseFS,
		defBtrfs,
		defExt4,
		ubootDir,
		preloadedKeys,
		preloadedFPs,
		isTTY,
	)
}

func runTUI(params wizardParams) error {
	th := params.Theme
	model := newWizardModel(params)
	prog := tea.NewProgram(model)
	finalModel, err := prog.Run()
	if err != nil {
		return err
	}
	wm, ok := finalModel.(*wizardModel)
	if !ok {
		return nil
	}

	if wm.installErr != nil {
		sErr := lipgloss.NewStyle().Foreground(th.Accent).Bold(true)
		fmt.Fprintf(os.Stderr, "%s %v\n", sErr.Render("✗"), wm.installErr)
		return exitErr{code: 1}
	}
	if wm.aborted {
		sWarn := lipgloss.NewStyle().Foreground(th.Warn)
		fmt.Fprintln(os.Stderr, sWarn.Render("! Installation cancelled."))
		return exitErr{code: 1}
	}

	sOk := lipgloss.NewStyle().Foreground(th.Success).Bold(true)
	sMuted := lipgloss.NewStyle().Foreground(th.Muted)
	if params.DryRun {
		fmt.Println(sOk.Render("✓ Dry-run finished (no data written)."))
		return nil
	}
	fmt.Println(sOk.Render(fmt.Sprintf("✓ NixOS (%s) installed onto %s.", wm.rootFS, params.EmmcDev)))
	if wm.powerOffRequested {
		fmt.Println(sMuted.Render("  Powering off now — unplug the USB drive before powering back on."))
		return params.Backend.PowerOff()
	}
	fmt.Println(sMuted.Render("  Next: run 'poweroff', unplug the USB drive, and power on the N1."))
	return nil
}

func runPlain(
	backend Backend,
	opts cliOptions,
	emmcDev, emmcSize, partBoot, partRoot, rootFS string,
	canChooseFS bool,
	defBtrfs, defExt4, ubootDir string,
	sshKeys string,
	sshFPs []string,
	isTTY bool,
) error {
	reader := bufio.NewReader(os.Stdin)

	if canChooseFS && isTTY && !opts.AssumeYes {
		for {
			fmt.Print("Root filesystem [btrfs/ext4] (default: btrfs): ")
			line, _ := reader.ReadString('\n')
			choice := strings.TrimSpace(line)
			if choice == "" {
				choice = "btrfs"
			}
			if choice == "btrfs" || choice == "ext4" {
				rootFS = choice
				break
			}
			fmt.Println("Please enter 'btrfs' or 'ext4'.")
		}
	}

	targetSystem := resolveTargetSystem(opts.CustomSystem, rootFS, defBtrfs, defExt4)
	fsDesc := "Btrfs compress=zstd"
	if rootFS == "ext4" {
		fsDesc = "ext4 noatime"
	}
	netStatus := "offline"
	if backend.HasNetwork() {
		netStatus = "online"
	}

	fmt.Println("================================================================")
	fmt.Println("Phicomm N1 -> Internal eMMC NixOS Installer")
	fmt.Println("================================================================")
	fmt.Printf("Target device : %s (%s)\n", emmcDev, emmcSize)
	fmt.Printf("System closure: %s\n", targetSystem)
	fmt.Printf("Boot partition: %s (FAT32, 512 MiB, LABEL=BOOT_EMMC)\n", partBoot)
	fmt.Printf("Root partition: %s (%s, LABEL=NIXOS_ROOT)\n", partRoot, fsDesc)
	fmt.Printf("Network       : %s\n", netStatus)
	fmt.Printf("WARNING: ALL DATA ON %s WILL BE ERASED!\n", emmcDev)
	fmt.Println("================================================================")

	if strings.TrimSpace(sshKeys) == "" && isTTY && !opts.AssumeYes {
		fmt.Println("\nSSH public key URL for root (default eMMC disables SSH password login):")
		fmt.Println("  e.g. https://github.com/<user>.keys — press Enter to skip")
		for {
			fmt.Print("HTTPS URL [skip]: ")
			line, _ := reader.ReadString('\n')
			url := strings.TrimSpace(line)
			if url == "" {
				break
			}
			keys, fps, err := backend.FetchSSHKeys(context.Background(), url)
			if err == nil {
				sshKeys = keys
				sshFPs = fps
				fmt.Println("==> Verified SSH key fingerprints:")
				for _, fp := range sshFPs {
					fmt.Println("  " + fp)
				}
				break
			}
			fmt.Fprintf(os.Stderr, "Warning: %v\n", err)
			fmt.Println("Please retry, press Enter to skip, or press Ctrl+C to abort.")
		}
	}

	rootPassword := ""
	if isTTY && !opts.AssumeYes {
		fmt.Println("\nLocal root password for HDMI/serial login (leave empty and press Enter to skip):")
		for {
			fmt.Print("Root password [skip]: ")
			pw1Bytes, err := term.ReadPassword(os.Stdin.Fd())
			fmt.Println()
			if err != nil {
				return fmt.Errorf("read root password: %w", err)
			}
			pw1 := string(pw1Bytes)
			if pw1 == "" {
				break
			}
			fmt.Print("Confirm root password: ")
			pw2Bytes, err := term.ReadPassword(os.Stdin.Fd())
			fmt.Println()
			if err != nil {
				return fmt.Errorf("confirm root password: %w", err)
			}
			if pw1 == string(pw2Bytes) {
				rootPassword = pw1
				break
			}
			fmt.Fprintln(os.Stderr, "Passwords do not match — please try again or press Enter to skip.")
		}
	}

	hasBakedAuth := opts.CustomSystem != "" || backend.HasBakedSSHKeys(targetSystem)
	if opts.AssumeYes {
		if !hasBakedAuth && strings.TrimSpace(sshKeys) == "" {
			return errors.New("refusing unattended install (--yes) without login credentials — pass --ssh-key-url https://..., populate /root/.ssh/authorized_keys, or pass a --system closure with SSH keys")
		}
	} else {
		if !hasBakedAuth && strings.TrimSpace(sshKeys) == "" && rootPassword == "" {
			fmt.Println("\nLOCKOUT WARNING: No SSH keys or local root password configured!")
			fmt.Println("Default eMMC disables SSH password login — both SSH and local console login will be locked.")
		}
		fmt.Printf("Type YES to erase %s and install NixOS: ", emmcDev)
		line, _ := reader.ReadString('\n')
		if strings.TrimSpace(line) != "YES" {
			fmt.Println("Aborted.")
			return exitErr{code: 1}
		}
	}

	cfg := InstallConfig{
		EmmcDev:        emmcDev,
		EmmcSize:       emmcSize,
		PartBoot:       partBoot,
		PartRoot:       partRoot,
		RootFS:         rootFS,
		TargetSystem:   targetSystem,
		UbootDir:       ubootDir,
		KeepPartitions: opts.KeepPartitions,
		SSHKeys:        sshKeys,
		RootPassword:   rootPassword,
	}

	stages := backend.BuildStages(cfg)
	summary, err := backend.RunInstall(context.Background(), cfg, func(idx int, status StageStatus) {
		if status == StageRunning && idx >= 0 && idx < len(stages) {
			fmt.Printf("==> %s\n", stages[idx].Title)
		}
	})
	if err != nil {
		return err
	}

	fmt.Println("================================================================")
	fmt.Println("Installation complete!")
	if summary != "" {
		fmt.Println(summary)
	}
	if rootFS == "ext4" && opts.CustomSystem == "" {
		fmt.Println("TIP: Use '.#emmc-ext4' (or ext4 fileSystems.\"/\") for future nixos-rebuild updates.")
	}
	if !hasBakedAuth && strings.TrimSpace(sshKeys) == "" {
		fmt.Println("NOTE: The default eMMC config disables SSH password login.")
		fmt.Println("      Add your SSH public key to /root/.ssh/authorized_keys or deploy your own flake.")
	}
	fmt.Println("Next: run 'poweroff', unplug the USB drive, and power on the N1.")
	fmt.Println("================================================================")
	return nil
}
