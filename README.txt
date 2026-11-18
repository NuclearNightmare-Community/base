Nuclear Nightmare base pack {{VERSION}}
=======================================

What this is
------------
The base pack every mod in the Nuclear Nightmare mod catalog needs. It holds:

- UE4SS {{UE4SS}}, copied unchanged from the official release
  (https://github.com/UE4SS-RE/RE-UE4SS/releases), with its stock mods,
  BPModLoaderMod enabled;
- Nucleus {{NUCLEUS_VERSION}}, the shared core the catalog's mods are built on;
- the installer Install-NNMods.ps1, this README and UE4SS's license
  (LICENSES/UE4SS-LICENSE.txt).

The same installer also comes as Install-NNMods.exe, a separate download
next to this zip on the release page (see 1a below).

It is made for game version {{GAME}}. After a game update, wait for a base
pack made for the new version.


1. Install
----------
Extract this zip anywhere outside the game folder, for example into your
Downloads folder. Find the game's install folder, the one that holds
NuclearNightmare\ (in Steam: right-click the game > Manage > Browse local
files). Close the game. Then open PowerShell in the extracted folder (in
Explorer: right-click inside the folder > Open in Terminal) and run, with
your game folder between the quotes:

    powershell -ExecutionPolicy Bypass -File .\Install-NNMods.ps1 -GameDir "<game folder>"

"-ExecutionPolicy Bypass" lets Windows run this one script for this one run;
it changes no setting. Install-NNMods.ps1 is a plain text file: open it in
Notepad to read what it does. It refuses a pack whose UE4SS isn't the pinned
build; it can't tell whether this zip was altered, so compare the zip's
SHA-256 with the one on the release page first. Before it writes anything it
checks the game's
NuclearNightmare\Binaries\Win64\ folder:

- No UE4SS there: it installs everything.
- This exact UE4SS build already there: it keeps it, with your settings,
  stock mods and mods.txt, adds only missing UE4SS files, and installs or
  updates Nucleus (a newer Nucleus is kept).
- This exact UE4SS build there but switched off (no dwmapi.dll, for example
  renamed to dwmapi.dll.off): it asks "Turn UE4SS back on? [y/N]". y puts
  this pack's dwmapi.dll back; anything else leaves UE4SS off, installs the
  rest and says so (the game then starts without mods until dwmapi.dll is
  back). To answer without being asked, add -Ue4ssOn true or
  -Ue4ssOn false; -Yes does not answer this question. Any other -Ue4ssOn
  value is refused, also when UE4SS isn't switched off.
- Anything else (another UE4SS build, another dwmapi.dll, a ue4ss\ folder
  without UE4SS.dll, or UE4SS files lying directly in Win64\): it stops and
  prints a "conflict:" line for each, with its SHA-256 and version. The
  catalog's mods need exactly UE4SS {{UE4SS}}, so it offers to move those
  files into a backup folder next to NuclearNightmare\
  (ue4ss-backup-<date>\) and then install this one. Answer y to accept; any
  other answer changes nothing. -Yes accepts without asking.

When this exact UE4SS was already there, it edits ue4ss\Mods\mods.txt
instead of replacing it: "Nucleus : 1" becomes the first line and your own
lines stay. Otherwise it writes this pack's mods.txt; after a back-up-and-
replace, your old mods.txt (with your old mod lines) is in the backup folder
under ue4ss\Mods\, and the installer says so.

It never overwrites or deletes a file it didn't install. Before it writes
over a file that is already there (a pak with the same name, an older or
unknown Nucleus, a mod folder you install again with -Mod, the mods.txt it
edits), it moves your file into the backup folder ue4ss-backup-<date>\, at
the same path under NuclearNightmare\, and prints a "backup: moved" line
for it. The backup folder is made only when something is moved; a later run
uses the same one. Files an earlier run of the installer wrote are simply
replaced.

If a mod folder it installs (ue4ss\Mods\<Name>\, Nucleus included) already
holds a different mod, one whose mod.json has another id, it stops before
writing anything and names both mods. Answer y to replace it: the old folder
moves to the backup folder and comes back on uninstall. Any other answer
changes nothing (exit code 1). -Yes answers y without asking. The same mod
in another version is simply updated.

Every change is printed. It records what it installed in
nn-mods-install.json, next to NuclearNightmare\; leave that file there, the
uninstall needs it. The last line says done (exit code 0), "refused:
<reason>" (exit code 1) or "declined: nothing was changed" (exit code 2).


1a. The installer as an .exe
----------------------------
Install-NNMods.exe is the same installer for those who prefer not to run a
script: it carries this exact Install-NNMods.ps1 inside and runs it with
Windows PowerShell, so it takes the same parameters, prints the same lines
and returns the same exit codes. It is a separate download on the release
page, not part of this zip.

The easy way: put Install-NNMods.exe, this zip (not extracted) and the mod
zips into one folder and double-click Install-NNMods.exe. Started without
arguments, it finds the game through Steam (or asks you to paste the game
folder), lists the base pack and the mod zips it found in its folder, and
asks before installing. When the game already has an install from it, it
offers to install/update, uninstall or quit. It waits for Enter before its
window closes. (Install-NNMods.ps1 run without arguments does the same with
the zips in its own folder.)

From PowerShell or a Command Prompt, with arguments, it works exactly as the
script. Put it into this extracted folder and run, in that folder:

    .\Install-NNMods.exe -GameDir "<game folder>"

(-Mod, -Yes, -Ue4ssOn and -Uninstall work as below.) Kept anywhere else, it needs
-Pack "<path to the base zip or the extracted folder>".

It is not code-signed (signing costs money), so Windows SmartScreen may say
"Windows protected your PC": click "More info", then "Run anyway".
Antivirus programs may also flag it by mistake, as happens to small
unsigned programs; then use Install-NNMods.ps1, which stays the documented
way. Compare the files with the SHA-256 values before running either:

    Install-NNMods.ps1   SHA-256 {{SCRIPT_SHA256}}
    Install-NNMods.exe   {{INSTALLER_EXE}}

In PowerShell: Get-FileHash .\Install-NNMods.exe -Algorithm SHA256


2. Installing and enabling a mod
--------------------------------
Pass the mod's zip to the installer (several as -Mod a.zip,b.zip):

    powershell -ExecutionPolicy Bypass -File .\Install-NNMods.ps1 -GameDir "<game folder>" -Mod "<path to the mod zip>"

It installs the mod's files and adds the mod's line, <Name> : 1, to mods.txt
above the comment lines before "Keybinds : 1". Run it again for later mods;
the base pack's files already in place are kept. A mod whose zip puts no
folder under ue4ss\Mods\ (paks only) needs no mods.txt line. To turn a mod
off, change its 1 to 0 in mods.txt.

Installing a mod again or updating it keeps your choices and settings:

- A mod you turned off in the Mod Manager stays off: its line stays
  "<Name> : 0" and the installer prints "mod: <Name> stays off". (A mod you
  turned off only by editing mods.txt by hand is turned on again, as
  before.) Nucleus and the Mod Manager itself are always turned on.
- A mod's settings (settings.json and settings.json.bak in its folder under
  ue4ss\Mods\, Nucleus's too) and the Mod Manager's own state.json stay
  where they are; each prints a "kept:" line. Only when you agree to replace
  a different mod in the same folder do its settings move to the backup
  folder with the rest of it.
- A mod pak you turned off (renamed to .pak.disabled) is updated under that
  name and stays off.

If the Mod Manager's state file can't be read, the installer says so in a
"mod-manager:" line and turns those mods on. A mod zip that contains
settings or Mod Manager state files is refused.


3. Uninstall
------------
Close the game and run:

    powershell -ExecutionPolicy Bypass -File .\Install-NNMods.ps1 -GameDir "<game folder>" -Uninstall

It removes what nn-mods-install.json records and puts everything in the
backup folder back where it was: a UE4SS it replaced goes back into
NuclearNightmare\Binaries\Win64\, and every file it moved aside goes back to
its path. Then the empty backup folder is removed. Before it changes
anything it checks that each backed-up file is still in the backup and that
nothing else now sits at its place; otherwise it stops and names the file.

If the installer found no UE4SS or replaced one, it removes the ue4ss\
folder. Anything in it that the installer didn't write (mods you added
later, UE4SS.log and other files UE4SS made) is not deleted: it is moved
into ue4ss-leftovers-<date>\ next to NuclearNightmare\, and each moved item
is printed. Files the installer wrote are removed even if you changed them
(for example UE4SS-settings.ini); copy such a file aside first if you want
to keep your changes.

If the installer found this exact UE4SS already there, it removes only what
it installed: files you added under ue4ss\ later stay where they are.

Files it installed that you turned off (renamed to .disabled, for example
by the Mod Manager) are removed too, and so are the mods.txt lines it added,
whether they now end in 1 or 0. Mod settings (settings.json) and the Mod
Manager's state are yours: they stay in place when the installer found this
exact UE4SS already there, and otherwise move into ue4ss-leftovers-<date>\
with the other files it didn't write.

If the installer only edited your mods.txt, it puts your original mods.txt
back when the file is unchanged since the install. If you changed it in the
meantime, it removes only the lines the installer added and leaves your
original in the backup folder (it says "kept:"), so the backup folder stays,
with that original mods.txt in it. Once you are happy with your current
mods.txt, you can delete the backup folder.


4. Installing by hand (if you can't run the script)
----------------------------------------------------
a. Check for an existing UE4SS. Open the folder that holds NuclearNightmare\
   and go to NuclearNightmare\Binaries\Win64\.
   - Neither dwmapi.dll nor a ue4ss\ folder there: go on to b.
   - There is a ue4ss\UE4SS.dll: compare its SHA-256 with the UE4SS.dll line
     in the list at the end of this file. In PowerShell:
         Get-FileHash .\ue4ss\UE4SS.dll -Algorithm SHA256
     If it matches, this UE4SS is already the right build: go on to b.
   - Any other dwmapi.dll or ue4ss\ (another UE4SS build, or UE4SS files
     lying directly in Win64\): move dwmapi.dll and the ue4ss\ folder (and
     any loose UE4SS files) into a backup folder outside Win64\, for example
     ue4ss-backup-<date>\. The catalog's mods need exactly this UE4SS build.

b. If you kept a matching UE4SS in a, first copy its
   NuclearNightmare\Binaries\Win64\ue4ss\Mods\mods.txt somewhere outside the
   game folder: extracting replaces it.

   Extract this zip into the folder that holds NuclearNightmare\ (not into
   NuclearNightmare\ itself). Windows' "Extract All" proposes a subfolder
   named after the zip (base-<version>); remove it from the path so the
   files go directly into the folder that holds NuclearNightmare\. The zip's
   own NuclearNightmare\ folder merges into the game's, and every file lands
   in its place. Let it replace files when asked.

   The shipped ue4ss\Mods\mods.txt already lists Nucleus first. If you
   copied your old mods.txt aside, add your own mod lines from it back into
   the new one, above "Keybinds : 1", with "Nucleus : 1" staying the first
   line.

c. To enable a mod, extract its zip the same way, into the folder that holds
   NuclearNightmare\. Then open
   NuclearNightmare\Binaries\Win64\ue4ss\Mods\mods.txt in a text editor and
   add the mod's line, <Name> : 1, above the line "Keybinds : 1" (never at
   the end). <Name> is the folder name the mod's zip puts under ue4ss\Mods\.
   Nucleus stays the first line. For example:
       Nucleus : 1
       ...
       MyMod : 1
       ; Built-in keybinds, do not move up!
       Keybinds : 1

d. To uninstall by hand: close the game. Delete the whole
   NuclearNightmare\Binaries\Win64\ue4ss\ folder (UE4SS also writes files of
   its own there, such as UE4SS.log) and
   NuclearNightmare\Binaries\Win64\dwmapi.dll. Then delete the other files
   listed at the end of this file (their paths are relative to the folder
   that holds NuclearNightmare\), this README, Install-NNMods.ps1 and
   LICENSES\UE4SS-LICENSE.txt, and the files of any mod zips you installed.
   If you made a backup in a, move its dwmapi.dll and ue4ss\ back into
   NuclearNightmare\Binaries\Win64\.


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
