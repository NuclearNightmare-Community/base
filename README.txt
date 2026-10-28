Nuclear Nightmare base pack {{VERSION}}
=======================================

What this is
------------
The base pack every mod in the Nuclear Nightmare mod catalog needs. It holds:

- UE4SS {{UE4SS}}, copied unchanged from the official release
  (https://github.com/UE4SS-RE/RE-UE4SS/releases), with its stock mods,
  BPModLoaderMod enabled;
- Nucleus {{NUCLEUS_VERSION}}, the shared core the catalog's mods are built on;
- this README and UE4SS's license (LICENSES/UE4SS-LICENSE.txt).

It is made for game version {{GAME}}. After a game update, wait for a base
pack made for the new version.


1. Check for an existing UE4SS first
------------------------------------
Open the folder that holds NuclearNightmare\ (the game's install folder; in
Steam: right-click the game > Manage > Browse local files), then go to
NuclearNightmare\Binaries\Win64\.

- Neither dwmapi.dll nor a ue4ss\ folder there: go on to step 2.
- There is a ue4ss\UE4SS.dll: compare its SHA-256 with the UE4SS.dll line in
  the list at the end of this file. In PowerShell:
      Get-FileHash .\ue4ss\UE4SS.dll -Algorithm SHA256
  If it matches, this UE4SS is already the right build: go on to step 2.
- Any other dwmapi.dll or ue4ss\ (another UE4SS build, or UE4SS files lying
  directly in Win64\): move dwmapi.dll and the ue4ss\ folder (and any loose
  UE4SS files) into a backup folder outside Win64\, for example
  ue4ss-backup-<date>\. The catalog's mods need exactly this UE4SS build.


2. Install
----------
If you kept a matching UE4SS in step 1, first copy its
NuclearNightmare\Binaries\Win64\ue4ss\Mods\mods.txt somewhere outside the game
folder: extracting replaces it.

Extract this zip into the folder that holds NuclearNightmare\ (not into
NuclearNightmare\ itself). Windows' "Extract All" proposes a subfolder named
after the zip (nn-base-<version>); remove it from the path so the files go
directly into the folder that holds NuclearNightmare\. The zip's own
NuclearNightmare\ folder merges into the game's, and every file lands in its
place. Let it replace files when asked.

The shipped ue4ss\Mods\mods.txt already lists Nucleus first. If you copied your
old mods.txt aside, add your own mod lines from it back into the new one, above
"Keybinds : 1", with "Nucleus : 1" staying the first line.


3. Enabling a mod
-----------------
Extract a mod's zip the same way, into the folder that holds NuclearNightmare\.
Then open NuclearNightmare\Binaries\Win64\ue4ss\Mods\mods.txt in a text editor
and add the mod's line, <Name> : 1, above the line "Keybinds : 1" (never at the
end). <Name> is the folder name the mod's zip puts under ue4ss\Mods\. A mod
whose zip puts no folder under ue4ss\Mods\ (paks only) needs no mods.txt line.
Nucleus stays the first line. For example:
    Nucleus : 1
    ...
    MyMod : 1
    ; Built-in keybinds, do not move up!
    Keybinds : 1

To turn a mod off, change its 1 to 0.


4. Uninstall
------------
Close the game. Delete the whole NuclearNightmare\Binaries\Win64\ue4ss\ folder
(UE4SS also writes files of its own there, such as UE4SS.log) and
NuclearNightmare\Binaries\Win64\dwmapi.dll. Then delete the other files listed
at the end of this file (their paths are relative to the folder that holds
NuclearNightmare\), this README and LICENSES\UE4SS-LICENSE.txt, and the files
of any mod zips you installed. If you made a backup in step 1, move its
dwmapi.dll and ue4ss\ back into NuclearNightmare\Binaries\Win64\.


Antivirus warnings
------------------
UE4SS zips have drawn Windows Defender false positives (UE4SS issue #1035,
https://github.com/UE4SS-RE/RE-UE4SS/issues/1035). The UE4SS maintainers say
the only fix is paid code signing. The UE4SS files in this pack are byte for
byte those of the official release, which you can download from
https://github.com/UE4SS-RE/RE-UE4SS/releases and compare, except
ue4ss\Mods\mods.txt, which differs only by the added first line
"Nucleus : 1". The SHA-256 of every file in this zip except this README is
listed below; in PowerShell:
    Get-FileHash <file> -Algorithm SHA256


Files (SHA-256, then the path inside the zip)
---------------------------------------------
{{FILES}}
