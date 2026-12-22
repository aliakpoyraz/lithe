# Security

Lithe runs with permissions that matter: it can read input events, change the system
proxy and, for two features, ask for an administrator password. Please report a weakness
privately.

**[Report a vulnerability](https://github.com/aliakpoyraz/lithe/security/advisories/new)**,
with the version, what an attacker needs, and what they get. Do not open a public issue
for it.

Only the latest release gets fixes. Lithe updates itself, and every update is checked
against an EdDSA signature and the Developer ID before it is installed.

## What counts

- Running code, or getting administrator rights, through Lithe
- Anything that survives Lithe quitting when it should not: the proxy, the lid-closed
  watchdog, a display left off
- A `lithe://` link or an imported settings file that does more than it says
- Data leaving the Mac that the README does not mention
