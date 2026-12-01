// Install-NNMods.exe: a launcher for the base pack's Install-NNMods.ps1. tools/release/base-pack.ps1 compiles it with
// Roslyn against the in-box .NET Framework 4 and embeds two resources unchanged: the script ("Install-NNMods.ps1")
// and the finished base pack zip ("base-<version>.zip"). The assembly attributes (title, product, versions) come
// from a file base-pack.ps1 generates next to this one.
//
// Every run writes both into %TEMP%\nn-mods-<guid>\ and runs the script there with the system's Windows
// PowerShell 5.1. NN_INSTALLER_EXE (this exe's full path), NN_INSTALLER_SCRIPT (the temp script) and
// NN_INSTALLER_PACK (the temp zip, the script's default -Pack) are set for the child only. The temp folder is
// deleted afterwards. The launcher's own failures print one line "refused: <reason>" and exit 1.
//
// Three modes, by the command line after argv[0]:
//   - any arguments other than a lone -NoWindow: the console mode of story 7, unchanged except for the default
//     -Pack, which is now the zip this exe carries (NN_INSTALLER_PACK), not the exe's folder:
//         powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<temp>\Install-NNMods.ps1" <command-line tail>
//     The tail is passed verbatim (never re-quoted); the child inherits the console handles (no redirection), so
//     prompts and piped answers behave as for the script; Ctrl+C is left to the child; exit code = the script's.
//   - no arguments (a double-click): a window. A console window that only this process owns is hidden first. The
//     script runs hidden, with no arguments and NN_INSTALLER_UI=1 (its guided mode's protocol, see
//     Install-NNMods.ps1), stdio redirected and PSModulePath removed (PowerShell 7's breaks 5.1's modules).
//     Steps, log lines, questions (Yes/No; a choice with one button per offered answer: Update, Uninstall, Turn mods
//     off, Turn mods on, Cancel; a folder picker) and the result are shown.
//   - a lone -NoWindow: the same child and protocol without a window (for tests): every line the script prints
//     is echoed to stdout and each question is answered by one line of this exe's stdin.
// Protocol parsing and answer mapping live in one class (Protocol) both use. Every line also goes to
// %LOCALAPPDATA%\nn-mods-installer\installer.log, overwritten each run. A script that ends without NN:RESULT is an
// unexpected stop: "The installer stopped unexpectedly", the log folder, exit 1. Otherwise the exit code is the
// script's.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

internal static class InstallNNMods
{
    internal const string Title = "Nuclear Nightmare mods installer";

    [STAThread]
    private static int Main()
    {
        string tail = Tail(Environment.CommandLine);
        string trimmed = tail.Trim();
        if (trimmed.Length == 0) return WindowMode.Run();
        if (string.Equals(trimmed, "-NoWindow", StringComparison.OrdinalIgnoreCase)) return NoWindowMode.Run();
        return ConsoleMode(tail);
    }

    // Story 7's launcher: the script with this exe's own command line, on this console.
    private static int ConsoleMode(string tail)
    {
        try { Console.CancelKeyPress += delegate (object sender, ConsoleCancelEventArgs e) { e.Cancel = true; }; }
        catch (Exception) { }

        Payload pl = null;
        try
        {
            string why;
            pl = Payload.Create(out why);
            if (pl == null) return Refuse(why);
            ProcessStartInfo psi = new ProcessStartInfo(pl.PowerShell);
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + pl.Script + "\"" + tail;
            psi.UseShellExecute = false;
            pl.SetEnvironment(psi);
            Process child;
            try { child = Process.Start(psi); }
            catch (Exception e) { return Refuse("could not start Windows PowerShell (" + pl.PowerShell + "): " + e.Message); }
            if (child == null) return Refuse("could not start Windows PowerShell (" + pl.PowerShell + ")");
            using (child)
            {
                child.WaitForExit();
                return child.ExitCode;
            }
        }
        catch (Exception e) { return Refuse("unexpected failure: " + e.Message); }
        finally
        {
            if (pl != null) pl.Dispose();
        }
    }

    // The command line after argv[0] (CommandLineToArgvW's rule for argv[0]: up to the closing quote when it
    // starts with one, else up to the first space or tab), with one leading space when anything follows.
    internal static string Tail(string line)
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

    internal static int Refuse(string reason)
    {
        try { Console.Out.WriteLine("refused: " + reason); Console.Out.Flush(); } catch (Exception) { }
        return 1;
    }

    internal static string Version()
    {
        try
        {
            object[] a = Assembly.GetExecutingAssembly().GetCustomAttributes(typeof(AssemblyInformationalVersionAttribute), false);
            if (a.Length > 0) return ((AssemblyInformationalVersionAttribute)a[0]).InformationalVersion;
        }
        catch (Exception) { }
        return "?";
    }
}

// The script and the base pack written into a private temp folder, and Windows PowerShell's path.
internal sealed class Payload : IDisposable
{
    private const string ScriptResource = "Install-NNMods.ps1";
    internal string Dir;
    internal string Script;
    internal string Pack;
    internal string Exe;
    internal string PowerShell;

    // Null with the reason when something is missing or can't be written.
    internal static Payload Create(out string why)
    {
        why = null;
        Payload p = new Payload();
        p.Exe = Path.GetFullPath(Assembly.GetExecutingAssembly().Location);
        p.PowerShell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        if (!File.Exists(p.PowerShell)) { why = "Windows PowerShell not found: " + p.PowerShell; return null; }

        Assembly asm = Assembly.GetExecutingAssembly();
        byte[] script;
        using (Stream s = asm.GetManifestResourceStream(ScriptResource))
        {
            if (s == null) { why = "this exe holds no " + ScriptResource; return null; }
            using (MemoryStream ms = new MemoryStream()) { s.CopyTo(ms); script = ms.ToArray(); }
        }
        string packName = null;
        foreach (string n in asm.GetManifestResourceNames())
        {
            if (n.StartsWith("base-", StringComparison.Ordinal) && n.EndsWith(".zip", StringComparison.Ordinal) && n.IndexOfAny(new char[] { '/', '\\', ':' }) < 0) { packName = n; break; }
        }
        if (packName == null) { why = "this exe holds no base pack (base-<version>.zip)"; return null; }

        string temp = Environment.GetEnvironmentVariable("TEMP");
        if (string.IsNullOrEmpty(temp)) temp = Path.GetTempPath();
        try
        {
            p.Dir = Path.Combine(Path.GetFullPath(temp), "nn-mods-" + Guid.NewGuid().ToString("D"));
            Directory.CreateDirectory(p.Dir);
            p.Script = Path.Combine(p.Dir, ScriptResource);
            File.WriteAllBytes(p.Script, script);
        }
        catch (Exception e)
        {
            p.Dispose();
            why = "could not write the installer script to the temp folder " + temp + ": " + e.Message;
            return null;
        }
        try
        {
            p.Pack = Path.Combine(p.Dir, packName);
            using (Stream s = asm.GetManifestResourceStream(packName))
            using (FileStream f = new FileStream(p.Pack, FileMode.CreateNew, FileAccess.Write))
            {
                s.CopyTo(f);
            }
        }
        catch (Exception e)
        {
            p.Dispose();
            why = "could not write the base pack to the temp folder " + temp + ": " + e.Message;
            return null;
        }
        return p;
    }

    internal void SetEnvironment(ProcessStartInfo psi)
    {
        psi.EnvironmentVariables["NN_INSTALLER_EXE"] = Exe;
        psi.EnvironmentVariables["NN_INSTALLER_SCRIPT"] = Script;
        psi.EnvironmentVariables["NN_INSTALLER_PACK"] = Pack;
    }

    public void Dispose()
    {
        if (Dir != null) { try { Directory.Delete(Dir, true); } catch (Exception) { } }
        Dir = null;
    }
}

// What the window or the console does with the script's protocol. Answers are returned as typed (a stdin line) or
// as the window's choice ("y"/"n", one of the offered letters, a path or ""); Protocol maps them.
internal interface IFront
{
    void Line(string raw);                          // every line the script prints, as printed
    void Step(int n, int total, string text);
    void Log(string line);                          // a line that is not a protocol line (stderr lines too)
    string Ask(string question);
    string Choose(string question, string offered); // offered: the answer letters, e.g. "iufq" or "ouq"
    string Folder(string question);
    void Result(string kind, string text);          // ok | declined | refused | failed (no NN:RESULT)
}

// Runs the script in UI mode and speaks its protocol (Install-NNMods.ps1, "UI mode"):
//   NN:STEP <n>|<total>|<text>   NN:ASK <q> -> y|n   NN:FOLDER <q> -> <path>|""
//   NN:CHOOSE <letters>|<q> -> one of the letters (iufq: update, uninstall, turn mods fully off, quit; ouq: turn
//                              mods back on, uninstall, quit)
//   NN:RESULT ok|declined|refused <text>
internal sealed class Protocol
{
    internal static readonly string LogDir = GetLogDir();
    internal static readonly string LogPath = Path.Combine(LogDir, "installer.log");
    internal string Kind;            // the NN:RESULT kind, or null
    internal string Text;
    internal int ExitCode = 1;
    private readonly IFront front;
    private readonly object sync = new object();
    private StreamWriter log;
    private Process child;
    private volatile bool finished;

    internal Protocol(IFront f) { front = f; }

    internal bool Finished { get { return finished; } }

    internal static string UnexpectedText()
    {
        return "The installer stopped unexpectedly. The log is in " + LogDir + ".";
    }

    private static string GetLogDir()
    {
        string local = Environment.GetEnvironmentVariable("LOCALAPPDATA");
        if (string.IsNullOrEmpty(local)) local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        if (string.IsNullOrEmpty(local)) local = Path.GetTempPath();
        return Path.Combine(local, "nn-mods-installer");
    }

    // The answer mapping, for typed lines and the window's choices alike.
    internal static string MapYesNo(string a)
    {
        string t = (a ?? "").Trim();
        return string.Equals(t, "y", StringComparison.OrdinalIgnoreCase) || string.Equals(t, "yes", StringComparison.OrdinalIgnoreCase) ? "y" : "n";
    }

    // A choice within the offered letters (a letter, or the words update/install, uninstall, off, on); anything
    // not offered is "q".
    internal static string MapChoice(string a, string offered)
    {
        string t = (a ?? "").Trim().ToLowerInvariant();
        if (t == "update" || t == "install") t = "i";
        else if (t == "uninstall") t = "u";
        else if (t == "off") t = "f";
        else if (t == "on") t = "o";
        if (t.Length == 1 && t[0] >= 'a' && t[0] <= 'z' && (offered ?? "").IndexOf(t[0]) >= 0) return t;
        return "q";
    }

    // "<letters>|<question>": the offered letters (a-z, at most 8) and the question. Without that prefix the
    // whole text is the question and the letters are "iuq".
    internal static void SplitChoice(string rest, out string offered, out string question)
    {
        offered = "iuq";
        question = rest;
        int bar = rest.IndexOf('|');
        if (bar < 1 || bar > 8) return;
        for (int i = 0; i < bar; i++) if (rest[i] < 'a' || rest[i] > 'z') return;
        offered = rest.Substring(0, bar);
        question = rest.Substring(bar + 1);
    }

    internal static string MapFolder(string a)
    {
        string t = (a ?? "").Replace("\r", "").Replace("\n", "").Trim();
        return t;
    }

    // The whole run. Never throws.
    internal void Run()
    {
        Payload pl = null;
        try
        {
            OpenLog();
            Write("==== Install-NNMods.exe " + InstallNNMods.Version() + " started " + DateTime.Now.ToString("s"));
            string why;
            pl = Payload.Create(out why);
            if (pl == null) { Write("refused: " + why); front.Line("refused: " + why); front.Log("refused: " + why); Stop(); return; }
            ProcessStartInfo psi = new ProcessStartInfo(pl.PowerShell);
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + pl.Script + "\"";
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardInput = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.StandardOutputEncoding = new UTF8Encoding(false);
            psi.StandardErrorEncoding = new UTF8Encoding(false);
            pl.SetEnvironment(psi);
            psi.EnvironmentVariables["NN_INSTALLER_UI"] = "1";
            // Windows PowerShell 5.1 computes its own module path; one inherited from PowerShell 7 breaks its modules.
            psi.EnvironmentVariables.Remove("PSModulePath");
            Write("start: " + pl.PowerShell + " " + psi.Arguments);
            Process p = Process.Start(psi);
            lock (sync) { child = p; }
            using (p)
            {
                p.ErrorDataReceived += delegate (object sender, DataReceivedEventArgs e)
                {
                    if (e.Data == null) return;
                    Write("stderr: " + e.Data);
                    try { front.Log("stderr: " + e.Data); } catch (Exception) { }
                };
                p.BeginErrorReadLine();
                string line;
                while ((line = p.StandardOutput.ReadLine()) != null) Handle(line, p);
                p.WaitForExit();
                Write("script exit " + p.ExitCode);
                if (Kind != null) ExitCode = p.ExitCode;
            }
            lock (sync) { child = null; }
            if (Kind == null) Stop();
        }
        catch (Exception e)
        {
            Write("launcher failure: " + e);
            if (Kind == null) Stop();
        }
        finally
        {
            if (pl != null) pl.Dispose();
            Write("==== exit " + ExitCode);
            lock (sync)
            {
                try { if (log != null) log.Dispose(); } catch (Exception) { }
                log = null;
            }
            finished = true;
        }
    }

    // The script ended without a result (or never started): an unexpected stop, exit 1.
    private void Stop()
    {
        Kind = "failed";
        Text = UnexpectedText();
        ExitCode = 1;
        Write("result: failed (no NN:RESULT)");
        try { front.Result(Kind, Text); } catch (Exception) { }
    }

    private void Handle(string line, Process p)
    {
        Write(line);
        front.Line(line);
        if (line.StartsWith("NN:STEP ", StringComparison.Ordinal))
        {
            string[] parts = line.Substring(8).Split(new char[] { '|' }, 3);
            int n, total;
            if (parts.Length == 3 && int.TryParse(parts[0], out n) && int.TryParse(parts[1], out total) && total >= 1 && n >= 1 && n <= total)
            {
                front.Step(n, total, parts[2]);
                return;
            }
        }
        else if (line.StartsWith("NN:ASK ", StringComparison.Ordinal))
        {
            Answer(p, MapYesNo(front.Ask(line.Substring(7))));
            return;
        }
        else if (line.StartsWith("NN:CHOOSE ", StringComparison.Ordinal))
        {
            string offered, question;
            SplitChoice(line.Substring(10), out offered, out question);
            Answer(p, MapChoice(front.Choose(question, offered), offered));
            return;
        }
        else if (line.StartsWith("NN:FOLDER ", StringComparison.Ordinal))
        {
            Answer(p, MapFolder(front.Folder(line.Substring(10))));
            return;
        }
        else if (line.StartsWith("NN:RESULT ", StringComparison.Ordinal))
        {
            string rest = line.Substring(10);
            int sp = rest.IndexOf(' ');
            string kind = sp < 0 ? rest : rest.Substring(0, sp);
            string text = sp < 0 ? "" : rest.Substring(sp + 1);
            if (Kind == null && (kind == "ok" || kind == "declined" || kind == "refused"))
            {
                Kind = kind;
                Text = text;
                front.Result(kind, text);
                return;
            }
        }
        front.Log(line);
    }

    // One answer line to the script, UTF-8 (the script reads its stdin as UTF-8 in UI mode).
    private void Answer(Process p, string a)
    {
        Write("answer: " + (a.Length == 0 ? "(none)" : a));
        try
        {
            byte[] b = new UTF8Encoding(false).GetBytes(a + "\r\n");
            Stream s = p.StandardInput.BaseStream;
            s.Write(b, 0, b.Length);
            s.Flush();
        }
        catch (Exception e) { Write("could not answer the script: " + e.Message); }
    }

    // The window closed or crashed while the script runs: stop it and what it started.
    internal void Kill()
    {
        Process p;
        lock (sync) { p = child; }
        if (p == null) return;
        try
        {
            Write("stopping the script");
            ProcessStartInfo k = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "taskkill.exe"), "/T /F /PID " + p.Id);
            k.UseShellExecute = false;
            k.CreateNoWindow = true;
            using (Process kp = Process.Start(k)) { kp.WaitForExit(15000); }
        }
        catch (Exception e) { Write("could not stop the script: " + e.Message); }
    }

    private void OpenLog()
    {
        try
        {
            Directory.CreateDirectory(LogDir);
            log = new StreamWriter(LogPath, false, new UTF8Encoding(false));
            log.AutoFlush = true;
        }
        catch (Exception) { log = null; }
    }

    internal void Write(string line)
    {
        lock (sync)
        {
            if (log == null) return;
            try { log.WriteLine(DateTime.Now.ToString("HH:mm:ss") + " " + line); } catch (Exception) { }
        }
    }

    // A failure outside Run (the window itself): logged (appended; Run may have closed the log).
    internal static void LogFailure(Exception e)
    {
        try
        {
            Directory.CreateDirectory(LogDir);
            File.AppendAllText(LogPath, DateTime.Now.ToString("HH:mm:ss") + " launcher failure: " + e + Environment.NewLine, new UTF8Encoding(false));
        }
        catch (Exception) { }
    }
}

// -NoWindow: the protocol on this console. Every script line is echoed; questions read one stdin line each.
internal sealed class NoWindowMode : IFront
{
    private readonly object sync = new object();

    internal static int Run()
    {
        try
        {
            NoWindowMode m = new NoWindowMode();
            Protocol pr = new Protocol(m);
            pr.Run();
            return pr.ExitCode;
        }
        catch (Exception e)
        {
            Protocol.LogFailure(e);
            try { Console.Out.WriteLine(Protocol.UnexpectedText()); } catch (Exception) { }
            return 1;
        }
    }

    private void Out(string s) { lock (sync) { try { Console.Out.WriteLine(s); Console.Out.Flush(); } catch (Exception) { } } }
    private static string ReadAnswer() { try { return Console.In.ReadLine() ?? ""; } catch (Exception) { return ""; } }

    public void Line(string raw) { Out(raw); }
    public void Step(int n, int total, string text) { }
    // Script lines are already echoed by Line; only its stderr is left (to this exe's stderr).
    public void Log(string line)
    {
        if (!line.StartsWith("stderr: ", StringComparison.Ordinal)) return;
        lock (sync) { try { Console.Error.WriteLine(line); Console.Error.Flush(); } catch (Exception) { } }
    }
    public string Ask(string question) { return ReadAnswer(); }
    public string Choose(string question, string offered) { return ReadAnswer(); }
    public string Folder(string question) { return ReadAnswer(); }
    public void Result(string kind, string text) { if (kind == "failed") Out(text); }
}

// No arguments: the window.
internal static class WindowMode
{
    [DllImport("kernel32.dll")] private static extern IntPtr GetConsoleWindow();
    [DllImport("kernel32.dll")] private static extern uint GetConsoleProcessList(uint[] list, uint count);
    [DllImport("kernel32.dll")] private static extern bool FreeConsole();
    [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr hWnd, int cmd);

    internal static int Run()
    {
        HideOwnConsole();
        SetupForm form = null;
        try
        {
            // A failure on the window's thread: one plain line, logged, exit 1 (never WinForms' exception dialog).
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += delegate (object sender, ThreadExceptionEventArgs e) { Crash(form, e.Exception); };
            AppDomain.CurrentDomain.UnhandledException += delegate (object sender, UnhandledExceptionEventArgs e)
            {
                Crash(form, e.ExceptionObject as Exception ?? new Exception("unknown failure"));
            };
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            form = new SetupForm();
            Application.Run(form);
            if (form.Crashed) return 1;
            return form.Protocol.Finished ? form.Protocol.ExitCode : 1;
        }
        catch (Exception e)
        {
            Crash(form, e);
            return 1;
        }
    }

    // A double-click gives this exe a console of its own: hide it (a brief flash at start is possible). A console
    // shared with a shell (the exe typed with no arguments) stays.
    private static void HideOwnConsole()
    {
        try
        {
            uint[] list = new uint[4];
            if (GetConsoleProcessList(list, (uint)list.Length) != 1) return;
            IntPtr h = GetConsoleWindow();
            if (h != IntPtr.Zero) ShowWindow(h, 0);
            FreeConsole();
        }
        catch (Exception) { }
    }

    private static int crashed;

    private static void Crash(SetupForm form, Exception e)
    {
        if (Interlocked.Exchange(ref crashed, 1) != 0) return;
        Protocol.LogFailure(e);
        try { if (form != null) { form.Crashed = true; form.Protocol.Kill(); } } catch (Exception) { }
        try { MessageBox.Show(Protocol.UnexpectedText(), InstallNNMods.Title, MessageBoxButtons.OK, MessageBoxIcon.Error); } catch (Exception) { }
        Environment.Exit(1);
    }
}

internal sealed class SetupForm : Form, IFront
{
    internal readonly Protocol Protocol;
    internal volatile bool Crashed;
    private readonly Label stepLabel = new Label();
    private readonly ProgressBar bar = new ProgressBar();
    private readonly Label elapsedLabel = new Label();
    private readonly TextBox box = new TextBox();
    private readonly Button closeButton = new Button();
    private readonly Button logButton = new Button();
    private readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
    private readonly Stopwatch watch = new Stopwatch();
    private Thread worker;
    private bool resultShown;

    internal SetupForm()
    {
        Protocol = new Protocol(this);
        Text = InstallNNMods.Title;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(680, 400);
        Font = new Font("Segoe UI", 9f);

        stepLabel.SetBounds(16, 14, 648, 44);
        stepLabel.Font = new Font("Segoe UI", 11f, FontStyle.Bold);
        stepLabel.Text = "Starting";
        bar.SetBounds(16, 62, 648, 18);
        bar.Minimum = 0;
        bar.Maximum = 3;
        elapsedLabel.SetBounds(16, 86, 648, 20);
        elapsedLabel.Text = "Elapsed 0:00";
        box.SetBounds(16, 112, 648, 230);
        box.Multiline = true;
        box.ReadOnly = true;
        box.ScrollBars = ScrollBars.Vertical;
        box.BackColor = SystemColors.Window;
        logButton.SetBounds(16, 356, 140, 28);
        logButton.Text = "Open log folder";
        logButton.Click += delegate { OpenLogFolder(); };
        closeButton.SetBounds(564, 356, 100, 28);
        closeButton.Text = "Close";
        closeButton.Enabled = false;
        closeButton.Click += delegate { Close(); };
        Controls.AddRange(new Control[] { stepLabel, bar, elapsedLabel, box, logButton, closeButton });

        timer.Interval = 1000;
        timer.Tick += delegate { ShowElapsed(); };
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        watch.Start();
        timer.Start();
        worker = new Thread(Protocol.Run);
        worker.IsBackground = true;
        worker.Start();
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (!resultShown && !Crashed)
        {
            e.Cancel = true;
            MessageBox.Show(this, "The installer is still working. Wait until it says it is done; then close this window.", Text,
                MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        if (worker != null) worker.Join(10000);
        base.OnFormClosing(e);
    }

    // --- IFront (called on the worker thread) ---

    public void Line(string raw) { }

    public void Step(int n, int total, string text)
    {
        Ui(delegate
        {
            bar.Maximum = total;
            bar.Value = Math.Max(0, Math.Min(total, n - 1));
            stepLabel.Text = "Step " + n + " of " + total + ": " + text;
        });
    }

    public void Log(string line)
    {
        Ui(delegate { box.AppendText((box.TextLength > 0 ? Environment.NewLine : "") + line); });
    }

    public string Ask(string question)
    {
        string a = "n";
        OnUi(delegate
        {
            a = MessageBox.Show(this, question, Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes ? "y" : "n";
        });
        return a;
    }

    public string Choose(string question, string offered)
    {
        string a = "q";
        OnUi(delegate { using (ChoiceDialog d = new ChoiceDialog(question, offered, Text)) { d.ShowDialog(this); a = d.Answer; } });
        return a;
    }

    public string Folder(string question)
    {
        string a = "";
        OnUi(delegate
        {
            using (FolderBrowserDialog d = new FolderBrowserDialog())
            {
                d.Description = question;
                d.ShowNewFolderButton = false;
                if (d.ShowDialog(this) == DialogResult.OK) a = d.SelectedPath ?? "";
            }
        });
        return a;
    }

    public void Result(string kind, string text)
    {
        Ui(delegate
        {
            resultShown = true;
            timer.Stop();
            watch.Stop();
            ShowElapsed();
            if (kind == "ok") bar.Value = bar.Maximum;
            stepLabel.Text = text;
            Log(text);
            closeButton.Enabled = true;
            closeButton.Focus();
        });
    }

    // --- helpers ---

    private void Ui(MethodInvoker a)
    {
        try { if (IsHandleCreated && !IsDisposed) BeginInvoke(a); } catch (Exception) { }
    }

    // Runs a modal question on the window's thread and waits for it.
    private void OnUi(MethodInvoker a)
    {
        if (IsDisposed) return;
        Invoke(a);
    }

    private void ShowElapsed()
    {
        TimeSpan t = watch.Elapsed;
        elapsedLabel.Text = "Elapsed " + ((int)t.TotalMinutes) + ":" + t.Seconds.ToString("00");
    }

    private void OpenLogFolder()
    {
        try
        {
            Directory.CreateDirectory(Protocol.LogDir);
            ProcessStartInfo p = new ProcessStartInfo(Path.Combine(Environment.GetEnvironmentVariable("WINDIR") ?? @"C:\Windows", "explorer.exe"), "\"" + Protocol.LogDir + "\"");
            p.UseShellExecute = false;
            Process.Start(p).Dispose();
        }
        catch (Exception) { }
    }
}

// One button per offered letter, labelled from one table, in the offered order. Accept is the first button that
// isn't Cancel; Cancel (and closing the dialog) answers "q".
internal sealed class ChoiceDialog : Form
{
    private static readonly string[,] Labels = { { "i", "Update" }, { "u", "Uninstall" }, { "f", "Turn mods off" }, { "o", "Turn mods on" }, { "q", "Cancel" } };
    private const int ButtonWidth = 110;
    private const int Gap = 10;
    internal string Answer = "q";

    internal static string ButtonText(string letter)
    {
        for (int i = 0; i < Labels.GetLength(0); i++) if (Labels[i, 0] == letter) return Labels[i, 1];
        return null;
    }

    internal ChoiceDialog(string question, string offered, string title)
    {
        Text = title;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        Font = new Font("Segoe UI", 9f);
        System.Collections.Generic.List<string> letters = new System.Collections.Generic.List<string>();
        foreach (char c in offered ?? "")
        {
            string k = c.ToString();
            if (ButtonText(k) != null && !letters.Contains(k)) letters.Add(k);
        }
        if (!letters.Contains("q")) letters.Add("q");
        int row = letters.Count * ButtonWidth + (letters.Count - 1) * Gap;
        int width = Math.Max(460, row + 32);
        ClientSize = new Size(width, 180);
        Label l = new Label();
        l.SetBounds(16, 14, width - 32, 110);
        l.Text = question;
        Controls.Add(l);
        int x = width - 16 - row;
        foreach (string k in letters)
        {
            Button b = MakeButton(ButtonText(k), x, k);
            Controls.Add(b);
            if (k == "q") CancelButton = b;
            else if (AcceptButton == null) AcceptButton = b;
            x += ButtonWidth + Gap;
        }
    }

    private Button MakeButton(string text, int x, string answer)
    {
        Button b = new Button();
        b.SetBounds(x, 136, ButtonWidth, 28);
        b.Text = text;
        b.Click += delegate { Answer = answer; Close(); };
        return b;
    }
}
