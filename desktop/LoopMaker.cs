// Loop Maker desktop wrapper.
// Hosts the Loop Maker web app (index.html + salamander-kit.js, embedded in this exe) in a
// WebView2 window. Everything it needs is packed inside the exe and unpacked to
// %LOCALAPPDATA%\LoopMaker on first run. Build with build-exe.ps1 (C# 5 / .NET Framework 4.8).
using System;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

static class Program
{
    public static readonly string Root = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LoopMaker");
    public static string AppDir { get { return Path.Combine(Root, "app"); } }
    public static string BinDir { get { return Path.Combine(Root, "bin"); } }

    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        try
        {
            Extract("index.html", AppDir);
            Extract("salamander-kit.js", AppDir);
            Extract("Microsoft.Web.WebView2.Core.dll", BinDir);
            Extract("Microsoft.Web.WebView2.WinForms.dll", BinDir);
            Extract("WebView2Loader.dll", BinDir);
        }
        catch (Exception ex)
        {
            MessageBox.Show("Loop Maker couldn't unpack its files:\n\n" + ex.Message, "Loop Maker",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }
        // The WebView2 .NET libraries live in BinDir, not next to the exe.
        AppDomain.CurrentDomain.AssemblyResolve += (s, e) =>
        {
            string p = Path.Combine(BinDir, new AssemblyName(e.Name).Name + ".dll");
            return File.Exists(p) ? Assembly.LoadFrom(p) : null;
        };
        Run();
    }

    // Kept separate so WebView2 types are only loaded after AssemblyResolve is hooked up.
    [MethodImpl(MethodImplOptions.NoInlining)]
    static void Run() { Application.Run(new MainForm()); }

    static void Extract(string name, string dir)
    {
        Directory.CreateDirectory(dir);
        string path = Path.Combine(dir, name);
        byte[] data;
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        {
            if (s == null) throw new Exception("Missing embedded file: " + name);
            using (MemoryStream ms = new MemoryStream()) { s.CopyTo(ms); data = ms.ToArray(); }
        }
        if (File.Exists(path) && Same(File.ReadAllBytes(path), data)) return;
        try { File.WriteAllBytes(path, data); }
        catch (IOException) { if (!File.Exists(path)) throw; } // in use by another open Loop Maker window
    }

    static bool Same(byte[] a, byte[] b)
    {
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }
}

class MainForm : Form
{
    readonly WebView2 web;

    public MainForm()
    {
        Text = "Loop Maker";
        Width = 1440; Height = 920;
        MinimumSize = new Size(800, 600);
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Color.FromArgb(12, 14, 19);
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

        web = new WebView2();
        web.Dock = DockStyle.Fill;
        web.DefaultBackgroundColor = Color.FromArgb(12, 14, 19);
        web.CreationProperties = new CoreWebView2CreationProperties();
        // Saved patterns and loaded samples live here.
        web.CreationProperties.UserDataFolder = Path.Combine(Program.Root, "WebView2");
        Controls.Add(web);
        Load += OnLoad;
    }

    async void OnLoad(object sender, EventArgs e)
    {
        try
        {
            CoreWebView2Environment.SetLoaderDllFolderPath(Program.BinDir);
            await web.EnsureCoreWebView2Async(null);
        }
        catch (Exception ex)
        {
            MessageBox.Show("Loop Maker needs the Microsoft Edge WebView2 Runtime (included with Windows 11).\n\n" +
                "Details: " + ex.Message, "Loop Maker", MessageBoxButtons.OK, MessageBoxIcon.Error);
            Close();
            return;
        }
        CoreWebView2 core = web.CoreWebView2;
        core.Settings.IsStatusBarEnabled = false;
        core.SetVirtualHostNameToFolderMapping("loopmaker.app", Program.AppDir, CoreWebView2HostResourceAccessKind.Allow);
        core.DownloadStarting += OnDownloadStarting;
        core.NewWindowRequested += (s, a) => { a.Handled = true; };
        core.DocumentTitleChanged += (s, a) => { Text = core.DocumentTitle; };
        web.Source = new Uri("https://loopmaker.app/index.html");
    }

    // "Export WAV" -> a normal Windows Save dialog instead of the browser download bar.
    void OnDownloadStarting(object sender, CoreWebView2DownloadStartingEventArgs e)
    {
        CoreWebView2Deferral deferral = e.GetDeferral();
        e.Handled = true;
        BeginInvoke(new Action(() =>
        {
            using (SaveFileDialog dlg = new SaveFileDialog())
            {
                dlg.Title = "Save loop";
                dlg.FileName = Path.GetFileName(e.ResultFilePath);
                dlg.Filter = "WAV audio (*.wav)|*.wav|All files (*.*)|*.*";
                dlg.InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyMusic);
                if (dlg.ShowDialog(this) == DialogResult.OK) e.ResultFilePath = dlg.FileName;
                else e.Cancel = true;
            }
            deferral.Complete();
        }));
    }
}
