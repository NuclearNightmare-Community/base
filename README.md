# Nuclear Nightmare base pack

The first download for playing Nuclear Nightmare with community mods. It contains:

- **UE4SS** (the pinned official build, `v3.0.1-1181-g83330635`, MIT licensed), the mod loader;
- **Nucleus (Mod Core)**, the shared core other mods build on;
- **Mod Manager**, which adds Manage Mods to the title screen;
- **Install-NNMods**, the installer that puts it all in place, adds mods, and uninstalls everything again.

Download `Install-NNMods.exe` from the latest [Release](../../releases) and double-click it: it carries the whole base pack, finds the game through Steam, asks before installing, and offers Update or Uninstall when you run it again. It is not code-signed, so Windows warns first: click "Run" on "The publisher could not be verified" (or "More info", then "Run anyway" if SmartScreen says "Windows protected your PC"); compare its SHA-256 with the one on the release page. The `base-<version>.zip` on the same page holds the same pack, its README and `Install-NNMods.ps1`, the script that stays the documented fallback (and adds mods with `-Mod`). Mods are listed in the signed catalog: <https://nuclearnightmare-community.github.io/catalog/>.

The installer never touches your saves and can remove everything it installed. This is an unofficial, community project, not affiliated with the game's developers.

Problems and questions: tell us on our Discord (see [getting help](https://github.com/NuclearNightmare-Community/.github/blob/main/SUPPORT.md)). Security problems: [SECURITY.md](https://github.com/NuclearNightmare-Community/.github/blob/main/SECURITY.md).
