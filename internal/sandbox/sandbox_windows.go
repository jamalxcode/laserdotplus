package sandbox

import (
	"errors"
	"fmt"
)

func denyNetwork(string) (Enforcement, error) {
	if IsEnforced() {
		return AlreadySandboxed, nil
	}
	return 0, errors.New("Windows Firewall does not block laserdotd.exe: reinstall Laserdot+ (its installer adds the rule) and keep the firewall on")
}

// FirewallRuleName names the installer's rules (one per direction).
const FirewallRuleName = "LaserdotPlus-engine-no-network"

// FirewallRules are the netsh commands the installer runs (as
// administrator) to block exe from the network, in and out.
func FirewallRules(exe string) [][]string {
	var out [][]string
	for _, dir := range []string{"out", "in"} {
		out = append(out, []string{"advfirewall", "firewall", "add", "rule",
			"name=" + FirewallRuleName, "dir=" + dir, "action=block", "program=" + exe, "enable=yes", "profile=any"})
	}
	return out
}

// RemoveFirewallRules: what the uninstaller runs.
func RemoveFirewallRules() []string {
	return []string{"advfirewall", "firewall", "delete", "rule", fmt.Sprintf("name=%s", FirewallRuleName)}
}
