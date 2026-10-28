// Install-NNMods.exe: a launcher for the base pack's Install-NNMods.ps1, which tools/release/base-pack.ps1
// embeds unchanged (resource "Install-NNMods.ps1") when it compiles this file with Roslyn against the in-box
// .NET Framework 4. The assembly attributes (title, product, versions) come from a file base-pack.ps1
// generates next to this one.
//
// At run time it writes the script to %TEMP%\nn-mods-<guid>\Install-NNMods.ps1 and runs it with the system's
// Windows PowerShell 5.1:
//     powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<temp>\Install-NNMods.ps1" <command-line tail>
// The tail is this exe's own command line after argv[0], passed verbatim (never re-quoted). The child inherits
// the console handles (stdin, stdout, stderr are not redirected), so prompts and piped answers behave as for
// the script. The launcher ignores Ctrl+C (the child handles it), returns the script's exit code and deletes
// the temp folder afterwards. NN_INSTALLER_EXE (this exe's full path) and NN_INSTALLER_SCRIPT (the temp
// script's path) are set for the child only; with them the script defaults -Pack to the exe's folder.
// The launcher's own failures print one line "refused: <reason>" and exit 1.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;

internal static class InstallNNMods
{
    private const string ResourceName = "Install-NNMods.ps1";

    private static int Main()
    {
        try { Console.CancelKeyPress += delegate (object sender, ConsoleCancelEventArgs e) { e.Cancel = true; }; }
        catch (Exception) { }

        string dir = null;
        try
        {
            string exe = Path.GetFullPath(Assembly.GetExecutingAssembly().Location);
            string powershell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            if (!File.Exists(powershell)) return Refuse("Windows PowerShell not found: " + powershell);

            byte[] script;
            using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(ResourceName))
            {
                if (s == null) return Refuse("this exe holds no " + ResourceName);
                using (MemoryStream ms = new MemoryStream()) { s.CopyTo(ms); script = ms.ToArray(); }
            }

            string temp = Environment.GetEnvironmentVariable("TEMP");
            if (string.IsNullOrEmpty(temp)) temp = Path.GetTempPath();
            string scriptPath;
            try
            {
                dir = Path.Combine(Path.GetFullPath(temp), "nn-mods-" + Guid.NewGuid().ToString("D"));
                Directory.CreateDirectory(dir);
                scriptPath = Path.Combine(dir, ResourceName);
                File.WriteAllBytes(scriptPath, script);
            }
            catch (Exception e) { return Refuse("could not write the installer script to the temp folder " + temp + ": " + e.Message); }

            ProcessStartInfo psi = new ProcessStartInfo(powershell);
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + scriptPath + "\"" + Tail(Environment.CommandLine);
            psi.UseShellExecute = false;
            psi.EnvironmentVariables["NN_INSTALLER_EXE"] = exe;
            psi.EnvironmentVariables["NN_INSTALLER_SCRIPT"] = scriptPath;
            Process child;
            try { child = Process.Start(psi); }
            catch (Exception e) { return Refuse("could not start Windows PowerShell (" + powershell + "): " + e.Message); }
            if (child == null) return Refuse("could not start Windows PowerShell (" + powershell + ")");
            using (child)
            {
                child.WaitForExit();
                return child.ExitCode;
            }
        }
        catch (Exception e) { return Refuse("unexpected failure: " + e.Message); }
        finally
        {
            if (dir != null) { try { Directory.Delete(dir, true); } catch (Exception) { } }
        }
    }

    // The command line after argv[0] (CommandLineToArgvW's rule for argv[0]: up to the closing quote when it
    // starts with one, else up to the first space or tab), with one leading space when anything follows.
    private static string Tail(string line)
    {
        int i = 0;
        if (line.Length > 0 && line[0] == '"')
        {
            i = line.IndexOf('"', 1);
            i = i < 0 ? line.Length : i + 1;
        }
        else
        {
            while (i < line.Length && line[i] != ' ' && line[i] != '\t') i++;
        }
        while (i < line.Length && (line[i] == ' ' || line[i] == '\t')) i++;
        return i < line.Length ? " " + line.Substring(i) : "";
    }

    private static int Refuse(string reason)
    {
        try { Console.Out.WriteLine("refused: " + reason); Console.Out.Flush(); } catch (Exception) { }
        return 1;
    }
}
