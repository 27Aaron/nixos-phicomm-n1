package main

import (
	"context"
	"fmt"
	"image/color"
	"os"
	"strings"
	"time"

	"charm.land/bubbles/v2/spinner"
	"charm.land/bubbles/v2/textinput"
	tea "charm.land/bubbletea/v2"
	"charm.land/lipgloss/v2"
)

type Theme struct {
	Accent     color.Color
	AccentSoft color.Color
	BG         color.Color
	Surface    color.Color
	Text       color.Color
	Muted      color.Color
	Info       color.Color
	Success    color.Color
	Warn       color.Color
}

func envOr(key, fallback string) string {
	v := strings.TrimSpace(os.Getenv(key))
	if v == "" {
		return fallback
	}
	return v
}

func LoadTheme() Theme {
	return Theme{
		Accent:     lipgloss.Color(envOr("N1_THEME_ACCENT", "#EE827C")),
		AccentSoft: lipgloss.Color(envOr("N1_THEME_ACCENT_SOFT", "#F29A94")),
		BG:         lipgloss.Color(envOr("N1_THEME_BG", "#1B1B1D")),
		Surface:    lipgloss.Color(envOr("N1_THEME_SURFACE", "#2C2C30")),
		Text:       lipgloss.Color(envOr("N1_THEME_TEXT", "#F2F2F4")),
		Muted:      lipgloss.Color(envOr("N1_THEME_MUTED", "#949499")),
		Info:       lipgloss.Color(envOr("N1_THEME_INFO", "#C2A2E8")),
		Success:    lipgloss.Color(envOr("N1_THEME_SUCCESS", "#8BC799")),
		Warn:       lipgloss.Color(envOr("N1_THEME_WARN", "#F2C478")),
	}
}

type wizardStage int

const (
	stageWaitNixDB wizardStage = iota
	stagePartition
	stageFilesystem
	stageSSHMode
	stageSSHURL
	stagePassword
	stageConfirm
	stageInstalling
	stageDone
	stageError
)

type sshFetchResultMsg struct {
	url          string
	keys         string
	fingerprints []string
	err          error
}

type nixDBReadyMsg struct {
	err error
}

type installStageMsg struct {
	index  int
	status StageStatus
}

type installResultMsg struct {
	summary string
	err     error
}

type installTickMsg time.Time

type netStatusMsg struct {
	online bool
}

func truncateWidth(s string, maxW int) string {
	if maxW <= 0 || lipgloss.Width(s) <= maxW {
		return s
	}
	if maxW <= 3 {
		var b strings.Builder
		for _, r := range s {
			if lipgloss.Width(b.String()+string(r)) > maxW {
				break
			}
			b.WriteRune(r)
		}
		return b.String()
	}
	limit := maxW - 3
	var b strings.Builder
	for _, r := range s {
		if lipgloss.Width(b.String()+string(r)) > limit {
			break
		}
		b.WriteRune(r)
	}
	return b.String() + "..."
}

type wizardParams struct {
	Backend              Backend
	Theme                Theme
	EmmcDev              string
	EmmcSize             string
	PartBoot             string
	PartRoot             string
	DefaultSystemBtrfs   string
	DefaultSystemExt4    string
	CustomSystem         string
	UbootDir             string
	InitialFS            string
	FSSet                bool
	CanChooseFS          bool
	KeepPartitions       bool
	KeepPartitionsLocked bool
	PreloadedSSHKeys     string
	PreloadedSSHFPs      []string
	InitialSSHURL        string
	DryRun               bool
}

type wizardModel struct {
	p                 wizardParams
	theme             Theme
	width             int
	height            int
	stage             wizardStage
	aborted           bool
	powerOffRequested bool
	netOnline         bool

	// Step 1 state
	partCursor     int // 0 = fresh, 1 = keep
	keepPartitions bool
	fsCursor       int // 0 = btrfs, 1 = ext4
	rootFS         string

	// Step 2 state
	sshModeCursor   int
	sshKeys         string
	sshFingerprints []string
	sshSourceLabel  string
	urlInput        textinput.Model
	sshFetching     bool
	sshErr          string
	fetchCancel     context.CancelFunc

	// Step 3 state
	pwInput        textinput.Model
	pwConfirmInput textinput.Model
	pwFocus        int // 0 = password, 1 = confirm
	pwErr          string
	rootPassword   string

	// Step 4 state
	confirmCursor int // 0 = Back, 1 = Erase & Install, 2 = Cancel

	// Step 5 state
	spinner       spinner.Model
	installStages []InstallStage
	installStart  time.Time
	installCh     chan tea.Msg
	diskSummary   string
	installErr    error
	doneCursor    int // 0 = Exit to Shell, 1 = Power Off Now
}

func newStyledInput(th Theme, placeholder string, password bool) textinput.Model {
	ti := textinput.New()
	ti.Prompt = "▸ "
	ti.Placeholder = placeholder
	ti.CharLimit = 512
	ti.SetVirtualCursor(true)
	if password {
		ti.EchoMode = textinput.EchoPassword
		ti.EchoCharacter = '•'
	}

	styles := textinput.DefaultDarkStyles()
	styles.Focused.Prompt = lipgloss.NewStyle().Foreground(th.Accent).Bold(true)
	styles.Focused.Text = lipgloss.NewStyle().Foreground(th.Text)
	styles.Focused.Placeholder = lipgloss.NewStyle().Foreground(th.Muted)
	styles.Blurred.Prompt = lipgloss.NewStyle().Foreground(th.Muted)
	styles.Blurred.Text = lipgloss.NewStyle().Foreground(th.Text)
	styles.Blurred.Placeholder = lipgloss.NewStyle().Foreground(th.Muted)
	styles.Cursor.Color = th.Accent
	styles.Cursor.Blink = false
	ti.SetStyles(styles)
	return ti
}

func newWizardModel(p wizardParams) *wizardModel {
	th := p.Theme
	sp := spinner.New(
		spinner.WithSpinner(spinner.MiniDot),
		spinner.WithStyle(lipgloss.NewStyle().Foreground(th.Accent).Bold(true)),
	)

	urlIn := newStyledInput(th, "https://github.com/username.keys", false)
	if p.InitialSSHURL != "" {
		urlIn.SetValue(p.InitialSSHURL)
	}
	pwIn := newStyledInput(th, "Leave empty and press Enter to skip", true)
	pwConfirm := newStyledInput(th, "Retype root password", true)
	pwConfirm.Prompt = "  "

	partCur := 0
	if p.KeepPartitions {
		partCur = 1
	}
	fsCur := 0
	if p.InitialFS == "ext4" {
		fsCur = 1
	}

	sshSource := ""
	if strings.TrimSpace(p.PreloadedSSHKeys) != "" {
		if p.InitialSSHURL != "" {
			sshSource = p.InitialSSHURL
		} else {
			sshSource = "/root/.ssh/authorized_keys"
		}
	}

	m := &wizardModel{
		p:               p,
		theme:           th,
		width:           80,
		height:          28,
		netOnline:       p.Backend.HasNetwork(),
		partCursor:      partCur,
		keepPartitions:  p.KeepPartitions,
		fsCursor:        fsCur,
		rootFS:          p.InitialFS,
		sshKeys:         p.PreloadedSSHKeys,
		sshFingerprints: p.PreloadedSSHFPs,
		sshSourceLabel:  sshSource,
		urlInput:        urlIn,
		pwInput:         pwIn,
		pwConfirmInput:  pwConfirm,
		confirmCursor:   0,
		spinner:         sp,
	}

	if p.Backend.IsRegistrationActivating() {
		m.stage = stageWaitNixDB
	} else {
		m.stage = m.firstInteractiveStage()
	}
	m.syncFocus()
	return m
}

func (m *wizardModel) firstInteractiveStage() wizardStage {
	if !m.p.KeepPartitionsLocked {
		return stagePartition
	}
	if m.p.CanChooseFS {
		return stageFilesystem
	}
	return stageSSHMode
}

func (m *wizardModel) targetSystem() string {
	if m.p.CustomSystem != "" {
		return m.p.CustomSystem
	}
	if m.rootFS == "ext4" {
		return m.p.DefaultSystemExt4
	}
	return m.p.DefaultSystemBtrfs
}

func (m *wizardModel) hasBakedAuth() bool {
	if m.p.CustomSystem != "" {
		return true
	}
	return m.p.Backend.HasBakedSSHKeys(m.targetSystem())
}

func (m *wizardModel) activeStepIndex() int {
	switch m.stage {
	case stageWaitNixDB, stagePartition, stageFilesystem:
		return 1
	case stageSSHMode, stageSSHURL:
		return 2
	case stagePassword:
		return 3
	case stageConfirm:
		return 4
	default:
		return 5
	}
}

func (m *wizardModel) syncFocus() {
	m.urlInput.Blur()
	m.pwInput.Blur()
	m.pwConfirmInput.Blur()

	switch m.stage {
	case stageSSHURL:
		m.urlInput.Prompt = "▸ "
		_ = m.urlInput.Focus()
	case stagePassword:
		if m.pwFocus == 0 {
			m.pwInput.Prompt = "▸ "
			m.pwConfirmInput.Prompt = "  "
			_ = m.pwInput.Focus()
		} else {
			m.pwInput.Prompt = "  "
			m.pwConfirmInput.Prompt = "▸ "
			_ = m.pwConfirmInput.Focus()
		}
	}
}

func (m *wizardModel) boxWidth() int {
	w := 76
	if m.width-4 < w {
		w = m.width - 4
	}
	if w < 54 {
		w = 54
	}
	if w > m.width {
		w = m.width
	}
	return w
}

func (m *wizardModel) updateInputWidths() {
	inW := m.boxWidth() - 10
	if inW < 24 {
		inW = 24
	}
	m.urlInput.SetWidth(inW)
	m.pwInput.SetWidth(inW)
	m.pwConfirmInput.SetWidth(inW)
}

func (m *wizardModel) Init() tea.Cmd {
	m.updateInputWidths()
	if m.stage == stageWaitNixDB {
		return tea.Batch(m.spinner.Tick, m.waitNixDBCmd())
	}
	return nil
}

func (m *wizardModel) waitNixDBCmd() tea.Cmd {
	return func() tea.Msg {
		err := m.p.Backend.WaitNixRegistration(context.Background())
		return nixDBReadyMsg{err: err}
	}
}

func (m *wizardModel) refreshNetworkCmd() tea.Cmd {
	backend := m.p.Backend
	return func() tea.Msg {
		return netStatusMsg{online: backend.HasNetwork()}
	}
}

func (m *wizardModel) canGoBack() bool {
	switch m.stage {
	case stagePartition:
		return false
	case stageFilesystem:
		return !m.p.KeepPartitionsLocked
	case stageSSHMode:
		return !m.p.KeepPartitionsLocked || m.p.CanChooseFS
	case stageSSHURL, stagePassword, stageConfirm:
		return true
	default:
		return false
	}
}

func (m *wizardModel) goBack() tea.Cmd {
	switch m.stage {
	case stageFilesystem:
		if !m.p.KeepPartitionsLocked {
			m.stage = stagePartition
		}
	case stageSSHMode:
		m.sshErr = ""
		if m.p.CanChooseFS {
			m.stage = stageFilesystem
		} else if !m.p.KeepPartitionsLocked {
			m.stage = stagePartition
		}
	case stageSSHURL:
		if m.fetchCancel != nil {
			m.fetchCancel()
			m.fetchCancel = nil
		}
		m.sshFetching = false
		m.sshErr = ""
		m.stage = stageSSHMode
	case stagePassword:
		m.pwErr = ""
		if m.pwFocus == 1 {
			m.pwFocus = 0
		} else {
			m.stage = stageSSHMode
		}
	case stageConfirm:
		m.stage = stagePassword
		m.pwFocus = 0
	}
	m.syncFocus()
	return nil
}

func (m *wizardModel) sshModeOptions() []string {
	if strings.TrimSpace(m.sshKeys) != "" {
		count := len(m.sshFingerprints)
		if count == 0 {
			count = len(strings.Split(strings.TrimSpace(m.sshKeys), "\n"))
		}
		src := truncateWidth(m.sshSourceLabel, 34)
		label := fmt.Sprintf("Keep loaded SSH keys (%d verified)", count)
		if src != "" {
			label = fmt.Sprintf("Keep loaded SSH keys (%d from %s)", count, src)
		}
		return []string{
			label,
			"Fetch from another HTTPS URL (e.g. https://github.com/<user>.keys)",
			"Clear SSH keys (skip)",
		}
	}
	return []string{
		"Skip (use local root password or add SSH keys later)",
		"Fetch from HTTPS URL (e.g. https://github.com/<user>.keys)",
	}
}

func (m *wizardModel) startSSHFetch(url string) tea.Cmd {
	url = strings.TrimSpace(url)
	if url == "" {
		m.sshErr = "Please enter an https:// URL or press Esc to go back."
		return nil
	}
	if !strings.HasPrefix(url, "https://") {
		m.sshErr = "URL must start with https://"
		return nil
	}
	if !m.p.Backend.HasNetwork() {
		m.netOnline = false
		m.sshErr = "No default network route detected. Connect Ethernet or run 'nmtui' first."
		return nil
	}
	m.netOnline = true

	ctx, cancel := context.WithCancel(context.Background())
	m.fetchCancel = cancel
	m.sshFetching = true
	m.sshErr = ""

	fetchCmd := func() tea.Msg {
		keys, fps, err := m.p.Backend.FetchSSHKeys(ctx, url)
		return sshFetchResultMsg{
			url:          url,
			keys:         keys,
			fingerprints: fps,
			err:          err,
		}
	}
	return tea.Batch(m.spinner.Tick, fetchCmd)
}

func waitNextInstallEvent(ch <-chan tea.Msg) tea.Cmd {
	return func() tea.Msg {
		msg, ok := <-ch
		if !ok {
			return nil
		}
		return msg
	}
}

func installElapsedTick() tea.Cmd {
	return tea.Tick(250*time.Millisecond, func(t time.Time) tea.Msg {
		return installTickMsg(t)
	})
}

func (m *wizardModel) startInstallation() tea.Cmd {
	cfg := InstallConfig{
		EmmcDev:        m.p.EmmcDev,
		EmmcSize:       m.p.EmmcSize,
		PartBoot:       m.p.PartBoot,
		PartRoot:       m.p.PartRoot,
		RootFS:         m.rootFS,
		TargetSystem:   m.targetSystem(),
		UbootDir:       m.p.UbootDir,
		KeepPartitions: m.keepPartitions,
		SSHKeys:        m.sshKeys,
		RootPassword:   m.rootPassword,
	}
	m.stage = stageInstalling
	m.installStages = m.p.Backend.BuildStages(cfg)
	m.installStart = time.Now()
	m.syncFocus()

	ch := make(chan tea.Msg, 32)
	m.installCh = ch

	go func() {
		defer close(ch)
		summary, err := m.p.Backend.RunInstall(context.Background(), cfg, func(index int, status StageStatus) {
			ch <- installStageMsg{index: index, status: status}
		})
		ch <- installResultMsg{summary: summary, err: err}
	}()

	return tea.Batch(
		m.spinner.Tick,
		installElapsedTick(),
		waitNextInstallEvent(ch),
	)
}

func (m *wizardModel) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.width = msg.Width
		m.height = msg.Height
		m.updateInputWidths()
		return m, nil

	case nixDBReadyMsg:
		if msg.err != nil {
			m.stage = stageError
			m.installErr = msg.err
			return m, nil
		}
		if err := m.p.Backend.CheckStorePath(m.targetSystem()); err != nil {
			m.stage = stageError
			m.installErr = err
			return m, nil
		}
		if m.p.CanChooseFS && m.p.Backend.CheckStorePath(m.p.DefaultSystemExt4) != nil {
			m.p.CanChooseFS = false
		}
		m.stage = m.firstInteractiveStage()
		m.syncFocus()
		return m, nil

	case sshFetchResultMsg:
		if !m.sshFetching {
			return m, nil
		}
		m.sshFetching = false
		m.fetchCancel = nil
		if msg.err != nil {
			if msg.err != context.Canceled {
				m.sshErr = msg.err.Error()
			}
			return m, nil
		}
		m.sshKeys = msg.keys
		m.sshFingerprints = msg.fingerprints
		m.sshSourceLabel = msg.url
		m.sshModeCursor = 0
		m.sshErr = ""
		m.stage = stagePassword
		m.pwFocus = 0
		m.syncFocus()
		return m, nil

	case installStageMsg:
		if msg.index >= 0 && msg.index < len(m.installStages) {
			m.installStages[msg.index].Status = msg.status
		}
		if m.installCh != nil {
			return m, waitNextInstallEvent(m.installCh)
		}
		return m, nil

	case installResultMsg:
		m.installCh = nil
		// Wipe root password from memory once install completes
		m.rootPassword = ""
		m.pwInput.Reset()
		m.pwConfirmInput.Reset()
		if msg.err != nil {
			m.installErr = msg.err
			m.stage = stageError
			return m, nil
		}
		m.diskSummary = msg.summary
		m.stage = stageDone
		m.doneCursor = 0
		return m, nil

	case installTickMsg:
		if m.stage == stageInstalling {
			return m, installElapsedTick()
		}
		return m, nil

	case netStatusMsg:
		m.netOnline = msg.online
		return m, nil

	case spinner.TickMsg:
		if m.stage == stageWaitNixDB || m.sshFetching || m.stage == stageInstalling {
			var cmd tea.Cmd
			m.spinner, cmd = m.spinner.Update(msg)
			return m, cmd
		}
		return m, nil

	case tea.KeyPressMsg:
		return m.handleKey(msg)
	}

	// Forward non-key messages (e.g. paste events) to active text inputs
	if m.stage == stageSSHURL && !m.sshFetching {
		var cmd tea.Cmd
		m.urlInput, cmd = m.urlInput.Update(msg)
		return m, cmd
	}
	if m.stage == stagePassword {
		var cmd tea.Cmd
		if m.pwFocus == 0 {
			m.pwInput, cmd = m.pwInput.Update(msg)
		} else {
			m.pwConfirmInput, cmd = m.pwConfirmInput.Update(msg)
		}
		return m, cmd
	}

	return m, nil
}

func (m *wizardModel) handleKey(msg tea.KeyPressMsg) (tea.Model, tea.Cmd) {
	key := msg.String()

	if key == "ctrl+c" {
		if m.stage == stageInstalling {
			// Ignore accidental Ctrl+C during critical bootloader/eMMC write
			return m, nil
		}
		if m.fetchCancel != nil {
			m.fetchCancel()
		}
		m.aborted = true
		return m, tea.Quit
	}

	switch m.stage {
	case stageWaitNixDB, stageInstalling:
		return m, nil

	case stagePartition:
		switch key {
		case "up", "k":
			if m.partCursor > 0 {
				m.partCursor--
				m.keepPartitions = m.partCursor == 1
			}
		case "down", "j":
			if m.partCursor < 1 {
				m.partCursor++
				m.keepPartitions = m.partCursor == 1
			}
		case "enter", "right", "l":
			m.keepPartitions = m.partCursor == 1
			if m.p.CanChooseFS {
				m.stage = stageFilesystem
				m.syncFocus()
				return m, nil
			}
			m.stage = stageSSHMode
			m.syncFocus()
			return m, m.refreshNetworkCmd()
		case "q":
			m.aborted = true
			return m, tea.Quit
		}
		return m, nil

	case stageFilesystem:
		switch key {
		case "up", "k":
			if m.fsCursor > 0 {
				m.fsCursor--
				m.rootFS = "btrfs"
			}
		case "down", "j":
			if m.fsCursor < 1 {
				m.fsCursor++
				m.rootFS = "ext4"
			}
		case "esc", "backspace", "left", "h":
			if m.canGoBack() {
				return m, m.goBack()
			}
		case "enter", "right", "l":
			if m.fsCursor == 1 {
				m.rootFS = "ext4"
			} else {
				m.rootFS = "btrfs"
			}
			m.stage = stageSSHMode
			m.syncFocus()
			return m, m.refreshNetworkCmd()
		}
		return m, nil

	case stageSSHMode:
		opts := m.sshModeOptions()
		hasLoaded := strings.TrimSpace(m.sshKeys) != ""
		if m.sshModeCursor >= len(opts) {
			m.sshModeCursor = 0
		}
		switch key {
		case "up", "k":
			if m.sshModeCursor > 0 {
				m.sshModeCursor--
			}
		case "down", "j":
			if m.sshModeCursor < len(opts)-1 {
				m.sshModeCursor++
			}
		case "esc", "backspace", "left", "h":
			if m.canGoBack() {
				return m, m.goBack()
			}
		case "enter", "right", "l":
			if hasLoaded {
				switch m.sshModeCursor {
				case 0: // Keep loaded SSH keys
					m.stage = stagePassword
					m.pwFocus = 0
					m.syncFocus()
				case 1: // Fetch from another HTTPS URL
					m.sshErr = ""
					m.stage = stageSSHURL
					m.syncFocus()
				case 2: // Clear SSH keys
					m.sshKeys = ""
					m.sshFingerprints = nil
					m.sshSourceLabel = ""
					m.sshModeCursor = 0
					m.stage = stagePassword
					m.pwFocus = 0
					m.syncFocus()
				}
			} else {
				if m.sshModeCursor == 0 {
					m.stage = stagePassword
					m.pwFocus = 0
					m.syncFocus()
				} else {
					m.sshErr = ""
					m.stage = stageSSHURL
					m.syncFocus()
				}
			}
		}
		return m, nil

	case stageSSHURL:
		if m.sshFetching {
			if key == "esc" {
				return m, m.goBack()
			}
			return m, nil
		}
		switch key {
		case "esc":
			return m, m.goBack()
		case "enter":
			return m, m.startSSHFetch(m.urlInput.Value())
		}
		m.sshErr = ""
		var cmd tea.Cmd
		m.urlInput, cmd = m.urlInput.Update(msg)
		return m, cmd

	case stagePassword:
		switch key {
		case "esc":
			return m, m.goBack()
		case "tab", "down":
			if m.pwFocus == 0 && m.pwInput.Value() != "" {
				m.pwFocus = 1
				m.pwErr = ""
				m.syncFocus()
			}
			return m, nil
		case "shift+tab", "up":
			if m.pwFocus == 1 {
				m.pwFocus = 0
				m.pwErr = ""
				m.syncFocus()
			}
			return m, nil
		case "enter":
			pw1 := m.pwInput.Value()
			pw2 := m.pwConfirmInput.Value()
			if m.pwFocus == 0 {
				if pw1 == "" {
					// Empty password -> skip local password
					m.rootPassword = ""
					m.pwConfirmInput.Reset()
					m.pwErr = ""
					m.stage = stageConfirm
					m.confirmCursor = 0
					m.syncFocus()
					return m, nil
				}
				m.pwFocus = 1
				m.pwErr = ""
				m.syncFocus()
				return m, nil
			}
			// Focus is on confirm field
			if pw1 == "" {
				m.rootPassword = ""
				m.pwConfirmInput.Reset()
				m.pwErr = ""
				m.stage = stageConfirm
				m.confirmCursor = 0
				m.syncFocus()
				return m, nil
			}
			if pw1 != pw2 {
				m.pwErr = "Passwords do not match — retype or press Esc to edit."
				m.pwConfirmInput.Reset()
				return m, nil
			}
			m.rootPassword = pw1
			m.pwErr = ""
			m.stage = stageConfirm
			m.confirmCursor = 0
			m.syncFocus()
			return m, nil
		}

		m.pwErr = ""
		var cmd tea.Cmd
		if m.pwFocus == 0 {
			m.pwInput, cmd = m.pwInput.Update(msg)
			if m.pwInput.Value() == "" {
				m.pwConfirmInput.Reset()
			}
		} else {
			m.pwConfirmInput, cmd = m.pwConfirmInput.Update(msg)
		}
		return m, cmd

	case stageConfirm:
		switch key {
		case "left", "h", "shift+tab":
			if m.confirmCursor > 0 {
				m.confirmCursor--
			}
		case "right", "l", "tab":
			if m.confirmCursor < 2 {
				m.confirmCursor++
			}
		case "esc", "backspace", "b":
			return m, m.goBack()
		case "1":
			if !m.p.KeepPartitionsLocked {
				m.stage = stagePartition
				m.syncFocus()
			} else if m.p.CanChooseFS {
				m.stage = stageFilesystem
				m.syncFocus()
			}
		case "2":
			m.stage = stageSSHMode
			m.syncFocus()
		case "3":
			m.stage = stagePassword
			m.pwFocus = 0
			m.syncFocus()
		case "y":
			m.confirmCursor = 1
		case "n":
			m.aborted = true
			return m, tea.Quit
		case "enter":
			switch m.confirmCursor {
			case 0: // <- Back
				return m, m.goBack()
			case 1: // Erase & Install
				return m, m.startInstallation()
			case 2: // Cancel
				m.aborted = true
				return m, tea.Quit
			}
		}
		return m, nil

	case stageDone:
		switch key {
		case "left", "h", "up", "k", "shift+tab":
			m.doneCursor = 0
		case "right", "l", "down", "j", "tab":
			m.doneCursor = 1
		case "q", "esc":
			m.powerOffRequested = false
			return m, tea.Quit
		case "enter":
			m.powerOffRequested = m.doneCursor == 1
			return m, tea.Quit
		}
		return m, nil

	case stageError:
		switch key {
		case "enter", "q", "esc":
			m.aborted = true
			return m, tea.Quit
		}
		return m, nil
	}

	return m, nil
}

// Rendering helpers

func (m *wizardModel) renderRoundedCard(borderColor color.Color, padV int, lines ...string) string {
	boxW := m.boxWidth()
	style := lipgloss.NewStyle().
		Border(lipgloss.RoundedBorder()).
		BorderForeground(borderColor).
		Width(boxW).
		Padding(padV, 3)
	return style.Render(strings.Join(lines, "\n"))
}

func (m *wizardModel) renderHeaderCard(compact bool) string {
	th := m.theme
	sTitle := lipgloss.NewStyle().Foreground(th.Accent).Bold(true)
	sMuted := lipgloss.NewStyle().Foreground(th.Muted)
	sInfo := lipgloss.NewStyle().Foreground(th.Info)
	sText := lipgloss.NewStyle().Foreground(th.Text)
	sBoldText := lipgloss.NewStyle().Foreground(th.Text).Bold(true)
	sSuccess := lipgloss.NewStyle().Foreground(th.Success)
	sWarn := lipgloss.NewStyle().Foreground(th.Warn)
	sPill := lipgloss.NewStyle().Background(th.Accent).Foreground(th.BG).Bold(true)

	fsSubtitle := "Btrfs (zstd)"
	fsLabel := "Root (Btrfs)"
	fsOpt := "zstd   "
	if m.rootFS == "ext4" {
		fsSubtitle = "ext4 (noatime)"
		fsLabel = "Root (ext4)"
		fsOpt = "noatime"
	}

	partModeTag := "fresh MBR"
	if m.keepPartitions {
		partModeTag = "keep MBR"
	}
	modeTag := "Offline Closure"
	if m.p.DryRun {
		modeTag = "Dry-Run Preview"
	}

	netStyled := sWarn.Bold(true).Render("offline")
	if m.netOnline {
		netStyled = sSuccess.Bold(true).Render("online")
	}

	colLabel := func(label string) string {
		return sInfo.Render(fmt.Sprintf("%-14s", label))
	}

	rDev := fmt.Sprintf("%s  %s  %s", colLabel("Target eMMC"), sBoldText.Render(fmt.Sprintf("%s (%s)", m.p.EmmcDev, m.p.EmmcSize)), sMuted.Render("· "+partModeTag))
	rBoot := fmt.Sprintf("%s  %s", colLabel("Boot (FAT32)"), sText.Render(fmt.Sprintf("%s  ·  512 MiB  ·  BOOT_EMMC", m.p.PartBoot)))
	rRoot := fmt.Sprintf("%s  %s", colLabel(fsLabel), sText.Render(fmt.Sprintf("%s  ·  %s  ·  NIXOS_ROOT", m.p.PartRoot, fsOpt)))
	rNet := fmt.Sprintf("%s  %s", colLabel("Network"), netStyled)

	activeStep := m.activeStepIndex()
	labels := []string{"Partition", "SSH Keys", "Password", "Confirm", "Install"}
	sep := sMuted.Render(" · ")
	var stepParts []string
	for i, lbl := range labels {
		idx := i + 1
		switch {
		case idx < activeStep || m.stage == stageDone:
			stepParts = append(stepParts, sSuccess.Render("✓ "+lbl))
		case idx == activeStep:
			stepParts = append(stepParts, sPill.Render(fmt.Sprintf(" %d. %s ", idx, lbl)))
		default:
			stepParts = append(stepParts, sMuted.Render(fmt.Sprintf("%d. %s", idx, lbl)))
		}
	}
	stepsBar := strings.Join(stepParts, sep)

	padV := 1
	if compact {
		padV = 0
	}

	if compact {
		return m.renderRoundedCard(th.Accent, padV,
			sTitle.Render("NixOS · Phicomm N1 eMMC Installer")+"  "+sMuted.Render("("+fsSubtitle+")"),
			rDev,
			rBoot,
			rRoot,
			stepsBar,
		)
	}

	return m.renderRoundedCard(th.Accent, padV,
		sTitle.Render("NixOS · Phicomm N1 eMMC Installer"),
		sMuted.Render(fmt.Sprintf("Amlogic S905D · %s · %s", fsSubtitle, modeTag)),
		"",
		rDev,
		rBoot,
		rRoot,
		rNet,
		"",
		stepsBar,
	)
}

func (m *wizardModel) renderMenu(header string, options []string, cursor int) string {
	th := m.theme
	sHeader := lipgloss.NewStyle().Foreground(th.AccentSoft)
	sSelected := lipgloss.NewStyle().Foreground(th.Accent)
	sCursor := lipgloss.NewStyle().Foreground(th.Accent).Bold(true)
	sUnselected := lipgloss.NewStyle().Foreground(th.Text)

	var lines []string
	lines = append(lines, "  "+sHeader.Render(header))
	for i, opt := range options {
		if i == cursor {
			lines = append(lines, sCursor.Render("▸ ")+sSelected.Render(opt))
		} else {
			lines = append(lines, "  "+sUnselected.Render(opt))
		}
	}
	return lipgloss.NewStyle().Width(m.boxWidth()).PaddingLeft(2).Render(strings.Join(lines, "\n"))
}

func (m *wizardModel) renderButton(label string, active bool, accent bool) string {
	th := m.theme
	if active {
		bg := th.Accent
		if !accent {
			bg = th.AccentSoft
		}
		return lipgloss.NewStyle().
			Background(bg).
			Foreground(th.BG).
			Bold(true).
			Padding(0, 2).
			Render(label)
	}
	return lipgloss.NewStyle().
		Background(th.Surface).
		Foreground(th.Text).
		Padding(0, 2).
		Render(label)
}

func (m *wizardModel) renderBody(compact bool) string {
	th := m.theme
	boxW := m.boxWidth()
	sHeader := lipgloss.NewStyle().Foreground(th.AccentSoft)
	sMuted := lipgloss.NewStyle().Foreground(th.Muted)
	sText := lipgloss.NewStyle().Foreground(th.Text)
	sSuccess := lipgloss.NewStyle().Foreground(th.Success)
	sWarn := lipgloss.NewStyle().Foreground(th.Warn)
	sAccent := lipgloss.NewStyle().Foreground(th.Accent)
	sInfo := lipgloss.NewStyle().Foreground(th.Info)

	indent := func(lines ...string) string {
		return lipgloss.NewStyle().Width(boxW).PaddingLeft(2).Render(strings.Join(lines, "\n"))
	}

	switch m.stage {
	case stageWaitNixDB:
		return indent(
			"  "+m.spinner.View()+" "+sText.Render("Waiting for first-boot Nix store registration..."),
			"    "+sMuted.Render("This runs once on the initial USB boot."),
		)

	case stagePartition:
		return m.renderMenu("Partitioning strategy:", []string{
			"Create fresh partition table (recommended, bootloader preserved)",
			"Keep existing partition table (reformat boot & root only)",
		}, m.partCursor)

	case stageFilesystem:
		return m.renderMenu("Root filesystem:", []string{
			"Btrfs (compress=zstd, recommended for 8 GB eMMC)",
			"ext4 (noatime, classic & SQLite/Docker friendly)",
		}, m.fsCursor)

	case stageSSHMode:
		return m.renderMenu(
			"SSH public key for root (default eMMC disables SSH password login):",
			m.sshModeOptions(),
			m.sshModeCursor,
		)

	case stageSSHURL:
		if m.sshFetching {
			return indent(
				"  "+sMuted.Render("HTTPS URL to authorized_keys / .pub file:"),
				"  "+m.spinner.View()+" "+sText.Render("Fetching & verifying SSH keys from "+strings.TrimSpace(m.urlInput.Value())+"..."),
			)
		}
		lines := []string{
			"  " + sHeader.Render("HTTPS URL to authorized_keys / .pub file:"),
			m.urlInput.View(),
		}
		if m.sshErr != "" {
			lines = append(lines, "  "+sWarn.Render("! "+m.sshErr))
		}
		return indent(lines...)

	case stagePassword:
		pw1 := m.pwInput.Value()
		pw2 := m.pwConfirmInput.Value()
		lines := []string{
			"  " + sHeader.Render("Set root password for local HDMI/serial login (leave empty to skip):"),
			m.pwInput.View(),
		}
		if pw1 != "" || m.pwFocus == 1 {
			confirmLabel := "  " + sMuted.Render("Confirm root password:")
			if m.pwFocus == 1 {
				confirmLabel = "  " + sHeader.Render("Confirm root password:")
			}
			lines = append(lines, confirmLabel, m.pwConfirmInput.View())
			if pw1 != "" && pw2 != "" {
				if pw1 == pw2 {
					lines = append(lines, "  "+sSuccess.Render("✓ Passwords match"))
				} else if len(pw2) >= len(pw1) {
					lines = append(lines, "  "+sWarn.Render("! Passwords do not match"))
				}
			}
		} else if m.rootPassword != "" {
			lines = append(lines, "  "+sSuccess.Render("✓ Root password set (press Enter to clear, or type a new one)"))
		}
		if m.pwErr != "" {
			lines = append(lines, "  "+sWarn.Render("! "+m.pwErr))
		}
		return indent(lines...)

	case stageConfirm:
		var blocks []string
		keyCount := 0
		if strings.TrimSpace(m.sshKeys) != "" {
			fps := m.sshFingerprints
			keyCount = len(fps)
			if keyCount == 0 {
				keyCount = len(strings.Split(strings.TrimSpace(m.sshKeys), "\n"))
			}
			maxFPs := 3
			if compact {
				maxFPs = 1
			}
			fpMaxW := boxW - 8
			var fpLines []string
			fpLines = append(fpLines, sSuccess.Bold(true).Render(fmt.Sprintf("Verified SSH Keys (%d)", keyCount)))
			for i, fp := range fps {
				if i >= maxFPs {
					fpLines = append(fpLines, sMuted.Render(fmt.Sprintf("... +%d more key(s)", len(fps)-maxFPs)))
					break
				}
				fp = truncateWidth(fp, fpMaxW)
				fpLines = append(fpLines, sText.Render(fp))
			}
			blocks = append(blocks, m.renderRoundedCard(th.Success, 0, fpLines...))
		}

		if !m.hasBakedAuth() && keyCount == 0 && m.rootPassword == "" {
			blocks = append(blocks, m.renderRoundedCard(th.Accent, 0,
				sAccent.Bold(true).Render("LOCKOUT WARNING: No SSH keys or root password configured"),
				sHeader.Render("SSH password login is off on eMMC — SSH & console login will lock."),
			))
		}

		pwStatus := "skipped"
		if m.rootPassword != "" {
			pwStatus = "set"
		}
		partSummary := "fresh"
		if m.keepPartitions {
			partSummary = "keep"
		}
		blocks = append(blocks, m.renderRoundedCard(th.Warn, 0,
			sWarn.Bold(true).Render(fmt.Sprintf("WARNING: ALL DATA ON %s (%s) WILL BE ERASED", m.p.EmmcDev, m.p.EmmcSize)),
			sMuted.Render(fmt.Sprintf("Partitions: %s  ·  FS: %s  ·  SSH keys: %d  ·  Password: %s", partSummary, m.rootFS, keyCount, pwStatus)),
		))

		btnRow := strings.Join([]string{
			m.renderButton("← Back", m.confirmCursor == 0, false),
			m.renderButton("Erase & Install", m.confirmCursor == 1, true),
			m.renderButton("Cancel", m.confirmCursor == 2, false),
		}, "  ")

		promptBlock := indent(
			"  "+sHeader.Render(fmt.Sprintf("Proceed with writing NixOS to %s?", m.p.EmmcDev)),
			"  "+btnRow,
		)
		blocks = append(blocks, promptBlock)

		gap := "\n\n"
		if compact {
			gap = "\n"
		}
		return strings.Join(blocks, gap)

	case stageInstalling:
		elapsed := time.Since(m.installStart).Round(time.Second)
		header := fmt.Sprintf("Installing NixOS onto %s", m.p.EmmcDev)
		var lines []string
		lines = append(lines,
			sAccent.Bold(true).Render(header)+"  "+sMuted.Render(fmt.Sprintf("(%s)", elapsed)),
		)
		if !compact {
			lines = append(lines, "")
		}
		for _, st := range m.installStages {
			switch st.Status {
			case StageDone:
				lines = append(lines, sSuccess.Bold(true).Render("✓")+" "+sText.Render(st.Title))
			case StageRunning:
				lines = append(lines, m.spinner.View()+" "+sText.Bold(true).Render(st.Title))
			case StageFailed:
				lines = append(lines, sAccent.Bold(true).Render("✗")+" "+sAccent.Render(st.Title))
			default:
				lines = append(lines, sMuted.Render("· "+st.Title))
			}
		}
		return m.renderRoundedCard(th.Surface, 0, lines...)

	case stageDone:
		var cardLines []string
		title := "✓ Installation Complete"
		if m.p.DryRun {
			title = "✓ Dry-Run Complete (No changes written to disk)"
		}
		cardLines = append(cardLines, sSuccess.Bold(true).Render(title))
		if m.diskSummary != "" {
			if !compact {
				cardLines = append(cardLines, "")
			}
			for _, dl := range strings.Split(m.diskSummary, "\n") {
				dl = truncateWidth(dl, boxW-8)
				cardLines = append(cardLines, sText.Render(dl))
			}
		}
		if !compact {
			cardLines = append(cardLines, "")
		}
		cardLines = append(cardLines, sHeader.Render("Next: power off, unplug the USB drive, and power on the N1."))
		if m.rootFS == "ext4" && m.p.CustomSystem == "" {
			cardLines = append(cardLines, sInfo.Render("Tip: use '.#emmc-ext4' for future nixos-rebuild updates."))
		}
		if !m.hasBakedAuth() && strings.TrimSpace(m.sshKeys) == "" {
			cardLines = append(cardLines, sWarn.Render("Note: SSH password login is off on eMMC — add SSH keys locally."))
		}

		card := m.renderRoundedCard(th.Success, 0, cardLines...)
		btns := indent("  " + strings.Join([]string{
			m.renderButton("Exit to Shell", m.doneCursor == 0, true),
			m.renderButton("Power Off Now", m.doneCursor == 1, false),
		}, "  "))
		gap := "\n\n"
		if compact {
			gap = "\n"
		}
		return card + gap + btns

	case stageError:
		errText := "unknown installation error"
		if m.installErr != nil {
			errText = m.installErr.Error()
		}
		var errLines []string
		errLines = append(errLines, sAccent.Bold(true).Render("✗ Installation Failed"))
		for _, l := range strings.Split(errText, "\n") {
			l = truncateWidth(l, boxW-8)
			errLines = append(errLines, sHeader.Render(l))
		}
		card := m.renderRoundedCard(th.Accent, 0, errLines...)
		btn := indent("  " + m.renderButton("Exit to Shell", true, true))
		return card + "\n" + btn
	}

	return ""
}

func (m *wizardModel) footerHint() string {
	backPart := ""
	if m.canGoBack() {
		backPart = " · Esc Back"
	}
	switch m.stage {
	case stageWaitNixDB:
		return "Waiting for Nix store DB · Ctrl+C Abort"
	case stagePartition:
		return "↑/↓ Navigate · Enter Select · Ctrl+C Abort"
	case stageFilesystem, stageSSHMode:
		return "↑/↓ Navigate · Enter Select" + backPart + " · Ctrl+C Abort"
	case stageSSHURL:
		if m.sshFetching {
			return "Esc Cancel Fetch · Ctrl+C Abort"
		}
		return "Paste or type HTTPS URL · Enter Verify · Esc Back · Ctrl+C Abort"
	case stagePassword:
		if m.pwFocus == 1 {
			return "Retype password · Enter Confirm · ↑/Esc Edit Password · Ctrl+C Abort"
		}
		if m.pwInput.Value() != "" {
			return "Enter Next · Ctrl+U Clear · Esc Back · Ctrl+C Abort"
		}
		return "Type password (or Enter to skip) · Esc Back · Ctrl+C Abort"
	case stageConfirm:
		return "←/→ Choose · Enter Confirm · 1-3 Edit Step · Esc Back · Ctrl+C Abort"
	case stageInstalling:
		return fmt.Sprintf("Writing NixOS onto %s — please do not power off...", m.p.EmmcDev)
	case stageDone:
		return "←/→ Choose · Enter Confirm · q Exit to Shell"
	case stageError:
		return "Enter / q Exit to Shell"
	default:
		return "Ctrl+C Abort"
	}
}

func (m *wizardModel) renderFooter() string {
	th := m.theme
	hint := truncateWidth(m.footerHint(), m.width)
	return lipgloss.NewStyle().
		Background(th.Surface).
		Foreground(th.Muted).
		Width(m.width).
		Align(lipgloss.Center).
		Render(hint)
}

func (m *wizardModel) composeStack(compact bool) string {
	header := m.renderHeaderCard(compact)
	body := m.renderBody(compact)
	gap := "\n\n"
	if compact {
		gap = "\n"
	}
	return header + gap + body
}

func (m *wizardModel) View() tea.View {
	w := m.width
	if w < 54 {
		w = 54
	}
	h := m.height
	if h < 18 {
		h = 18
	}

	availH := h - 1 // Reserve 1 row at bottom for pinned surface footer
	stack := m.composeStack(false)
	stackLines := strings.Split(stack, "\n")
	if len(stackLines) > availH {
		// Switch seamlessly to compact spacing so small terminals (e.g. 80x24) never overflow or scroll
		stack = m.composeStack(true)
		stackLines = strings.Split(stack, "\n")
		if len(stackLines) > availH {
			stackLines = stackLines[:availH]
		}
	}

	// Anchor topY steadily so header card never jumps up/down across normal steps,
	// clamping gently upward only when a taller step (like Step 4 Confirm) needs room.
	anchorTopY := (h - 26) / 2
	if anchorTopY < 1 {
		anchorTopY = 1
	}
	maxTopY := availH - len(stackLines)
	if maxTopY < 0 {
		maxTopY = 0
	}
	topY := anchorTopY
	if topY > maxTopY {
		topY = maxTopY
	}

	centeredStack := lipgloss.PlaceHorizontal(w, lipgloss.Center, strings.Join(stackLines, "\n"))
	var canvasLines []string
	for i := 0; i < topY; i++ {
		canvasLines = append(canvasLines, "")
	}
	canvasLines = append(canvasLines, strings.Split(centeredStack, "\n")...)
	for len(canvasLines) < availH {
		canvasLines = append(canvasLines, "")
	}
	if len(canvasLines) > availH {
		canvasLines = canvasLines[:availH]
	}
	canvasLines = append(canvasLines, m.renderFooter())

	v := tea.NewView(strings.Join(canvasLines, "\n"))
	v.AltScreen = true
	v.WindowTitle = "NixOS · Phicomm N1 eMMC Installer"
	return v
}
