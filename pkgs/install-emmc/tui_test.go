package main

import (
	"strings"
	"testing"
	"time"
	"unicode/utf8"

	tea "charm.land/bubbletea/v2"
	"charm.land/lipgloss/v2"
)

func keyPress(code rune, text string) tea.KeyPressMsg {
	return tea.KeyPressMsg(tea.Key{Code: code, Text: text})
}

func makeTestWizard() (*wizardModel, *DryRunBackend) {
	backend := NewDryRunBackend()
	backend.StepDuration = 1 * time.Millisecond
	m := newWizardModel(wizardParams{
		Backend:              backend,
		Theme:                LoadTheme(),
		EmmcDev:              "/dev/mmcblk1",
		EmmcSize:             "7.3G",
		PartBoot:             "/dev/mmcblk1p1",
		PartRoot:             "/dev/mmcblk1p2",
		DefaultSystemBtrfs:   "/nix/store/mock-btrfs",
		DefaultSystemExt4:    "/nix/store/mock-ext4",
		UbootDir:             "/nix/store/mock-uboot",
		InitialFS:            "btrfs",
		CanChooseFS:          true,
		KeepPartitions:       false,
		KeepPartitionsLocked: false,
		DryRun:               true,
	})
	_, _ = m.Update(tea.WindowSizeMsg{Width: 96, Height: 30})
	return m, backend
}

func TestWizardBackAndForwardNavigation(t *testing.T) {
	m, _ := makeTestWizard()

	if m.stage != stagePartition {
		t.Fatalf("expected stagePartition, got %v", m.stage)
	}

	// Select "Keep existing partition table" -> advances to stageFilesystem
	_, _ = m.Update(keyPress(tea.KeyDown, ""))
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	if !m.keepPartitions || m.stage != stageFilesystem {
		t.Fatalf("expected keepPartitions=true & stageFilesystem, got keep=%v stage=%v", m.keepPartitions, m.stage)
	}

	// Press Esc -> returns to stagePartition preserving cursor=1
	_, _ = m.Update(keyPress(tea.KeyEsc, ""))
	if m.stage != stagePartition || m.partCursor != 1 {
		t.Fatalf("expected back at stagePartition cursor=1, got stage=%v cursor=%d", m.stage, m.partCursor)
	}

	// Switch back to fresh partitions -> select ext4 -> advance to stageSSHMode
	_, _ = m.Update(keyPress(tea.KeyUp, ""))
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	_, _ = m.Update(keyPress(tea.KeyDown, ""))
	if m.rootFS != "ext4" {
		t.Fatalf("expected live rootFS preview 'ext4', got %q", m.rootFS)
	}
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	if m.stage != stageSSHMode {
		t.Fatalf("expected stageSSHMode, got %v", m.stage)
	}

	// Enter URL sub-stage, then press Esc to return to stageSSHMode
	_, _ = m.Update(keyPress(tea.KeyDown, ""))
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	if m.stage != stageSSHURL {
		t.Fatalf("expected stageSSHURL, got %v", m.stage)
	}
	_, _ = m.Update(keyPress(tea.KeyEsc, ""))
	if m.stage != stageSSHMode {
		t.Fatalf("expected back at stageSSHMode, got %v", m.stage)
	}

	// Skip SSH keys -> advance to stagePassword -> skip password -> stageConfirm
	_, _ = m.Update(keyPress(tea.KeyUp, ""))
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	if m.stage != stagePassword {
		t.Fatalf("expected stagePassword, got %v", m.stage)
	}
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	if m.stage != stageConfirm {
		t.Fatalf("expected stageConfirm, got %v", m.stage)
	}

	// Lockout warning must be visible when both SSH keys and root password were skipped
	view := m.View().Content
	if !strings.Contains(view, "LOCKOUT WARNING") {
		t.Fatalf("expected LOCKOUT WARNING on confirm view when no credentials set")
	}

	// Jump directly back to Step 1 using shortcut key '1'
	_, _ = m.Update(keyPress('1', "1"))
	if m.stage != stagePartition {
		t.Fatalf("expected direct jump to stagePartition via '1', got %v", m.stage)
	}
}

func TestPasswordMatchAndMismatch(t *testing.T) {
	m, _ := makeTestWizard()
	m.stage = stagePassword
	m.syncFocus()

	m.pwInput.SetValue("secret123")
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	if m.pwFocus != 1 {
		t.Fatalf("expected focus to move to confirm field, got %d", m.pwFocus)
	}

	m.pwConfirmInput.SetValue("wrong")
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	if m.stage != stagePassword || m.pwErr == "" {
		t.Fatalf("expected mismatch error on stagePassword, got stage=%v err=%q", m.stage, m.pwErr)
	}

	m.pwConfirmInput.SetValue("secret123")
	_, _ = m.Update(keyPress(tea.KeyEnter, ""))
	if m.stage != stageConfirm || m.rootPassword != "secret123" {
		t.Fatalf("expected advance to stageConfirm with password set, got stage=%v", m.stage)
	}

	// Lockout warning must disappear once password is set
	if strings.Contains(m.View().Content, "LOCKOUT WARNING") {
		t.Fatalf("unexpected LOCKOUT WARNING when root password is set")
	}
}

func TestViewportNeverOverflowsOnSmallAndLargeTerminals(t *testing.T) {
	sizes := [][2]int{
		{80, 24},
		{64, 20},
		{100, 30},
		{132, 42},
	}
	stages := []wizardStage{
		stageWaitNixDB,
		stagePartition,
		stageFilesystem,
		stageSSHMode,
		stageSSHURL,
		stagePassword,
		stageConfirm,
		stageInstalling,
		stageDone,
		stageError,
	}

	for _, sz := range sizes {
		m, _ := makeTestWizard()
		m.sshKeys = "ssh-ed25519 AAAA... a\nssh-ed25519 BBBB... b\n"
		m.sshFingerprints = []string{
			"256 SHA256:aaa user1@host (ED25519)",
			"256 SHA256:bbb user2@host (ED25519)",
			"256 SHA256:ccc user3@host (ED25519)",
			"256 SHA256:ddd user4@host (ED25519)",
		}
		m.installStages = BuildDefaultStages(InstallConfig{
			EmmcDev:  "/dev/mmcblk1",
			PartBoot: "/dev/mmcblk1p1",
			PartRoot: "/dev/mmcblk1p2",
			RootFS:   "btrfs",
		})
		m.diskSummary = "Filesystem Type Size Used Avail Use% Mounted on\n/dev/mmcblk1p2 btrfs 6.5G 732M 5.8G 12% /mnt"
		_, _ = m.Update(tea.WindowSizeMsg{Width: sz[0], Height: sz[1]})

		for _, st := range stages {
			m.stage = st
			v := m.View()
			lines := strings.Split(v.Content, "\n")
			if len(lines) != sz[1] {
				t.Fatalf("size %dx%d stage %v rendered %d lines, expected exact %d lines (no scrolling)", sz[0], sz[1], st, len(lines), sz[1])
			}
		}
	}
}

func TestCardBorderAlignmentAndPreview(t *testing.T) {
	m, _ := makeTestWizard()
	m.sshKeys = "ssh-ed25519 AAAA... user@host\n"
	m.sshFingerprints = []string{"256 SHA256:Jv8J0S8RK05t2BlYEf904facGw62hvTb1n6RNkM+/As user@host (ED25519)"}
	m.rootPassword = "secret"
	m.stage = stageConfirm
	_, _ = m.Update(tea.WindowSizeMsg{Width: 96, Height: 32})

	v := m.View()
	// Strip ANSI CSI sequences to verify exact cell geometry of all stacked cards
	plain := stripANSI(v.Content)
	t.Log("\n" + plain)

	leftCols := map[int]bool{}
	for _, line := range strings.Split(plain, "\n") {
		idx := strings.IndexAny(line, "╭╰")
		if idx >= 0 {
			// Measure rune index up to border corner
			col := len([]rune(line[:idx]))
			leftCols[col] = true
		}
	}
	if len(leftCols) != 1 {
		t.Fatalf("expected all stacked cards to align on a single left column, got columns: %v", leftCols)
	}
}

func TestTruncateWidthPreservesUTF8(t *testing.T) {
	samples := []string{
		"↑/↓ Navigate · Enter Select · Esc Back · Ctrl+C Abort",
		"←/→ Choose · Enter Confirm · 1-3 Edit Step · Esc Back · Ctrl+C Abort",
		"中文路径/测试字符串/nixos-phicomm-n1",
	}
	for _, s := range samples {
		for _, maxW := range []int{3, 8, 15, 24, 40} {
			got := truncateWidth(s, maxW)
			if !utf8.ValidString(got) {
				t.Fatalf("truncateWidth(%q, %d) produced invalid UTF-8: %q", s, maxW, got)
			}
			if w := lipgloss.Width(got); w > maxW {
				t.Fatalf("truncateWidth(%q, %d) width=%d exceeds %d: %q", s, maxW, w, maxW, got)
			}
		}
	}
}

type countingNetBackend struct {
	*DryRunBackend
	hasNetCalls int
}

func (c *countingNetBackend) HasNetwork() bool {
	c.hasNetCalls++
	return c.DryRunBackend.HasNetwork()
}

func TestViewCachesNetworkStatusWithoutPerFrameProbes(t *testing.T) {
	cb := &countingNetBackend{DryRunBackend: NewDryRunBackend()}
	m := newWizardModel(wizardParams{
		Backend:            cb,
		Theme:              LoadTheme(),
		EmmcDev:            "/dev/mmcblk1",
		EmmcSize:           "7.3G",
		PartBoot:           "/dev/mmcblk1p1",
		PartRoot:           "/dev/mmcblk1p2",
		DefaultSystemBtrfs: "/nix/store/mock-btrfs",
		DefaultSystemExt4:  "/nix/store/mock-ext4",
		UbootDir:           "/nix/store/mock-uboot",
		InitialFS:          "btrfs",
		CanChooseFS:        true,
		DryRun:             true,
	})
	if cb.hasNetCalls != 1 {
		t.Fatalf("expected 1 initial HasNetwork call, got %d", cb.hasNetCalls)
	}
	for i := 0; i < 20; i++ {
		_ = m.View()
	}
	if cb.hasNetCalls != 1 {
		t.Fatalf("View() must not probe HasNetwork on render; got %d calls", cb.hasNetCalls)
	}
}

func stripANSI(s string) string {
	var out strings.Builder
	inEsc := false
	for i := 0; i < len(s); i++ {
		if s[i] == '\x1b' {
			inEsc = true
			continue
		}
		if inEsc {
			if (s[i] >= 'A' && s[i] <= 'Z') || (s[i] >= 'a' && s[i] <= 'z') {
				inEsc = false
			}
			continue
		}
		out.WriteByte(s[i])
	}
	return out.String()
}
