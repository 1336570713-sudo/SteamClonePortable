// SteamClonePortable - native .NET Framework launcher (no console window).
//
// Build (on a Windows runner with the .NET Framework 4.x C# compiler):
//   csc /nologo /target:winexe /optimize+ /out:SteamClone.exe
//       /r:System.Windows.Forms.dll
//       /resource:SteamClone.ps1,SteamClone.ps1 Launcher.cs
//
// SteamClone.ps1 is embedded as a managed resource. At runtime the launcher
// extracts it to a temp folder and starts Windows PowerShell 5.1, injecting
// the REAL exe directory so that settings / snapshot / self-deployment never
// point at the temporary extraction folder.

using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("SteamClonePortable")]
[assembly: AssemblyProduct("SteamClonePortable")]
[assembly: AssemblyDescription("U-disk portable Steam client clone/install tool")]
[assembly: AssemblyVersion("1.0.2.0")]
[assembly: AssemblyFileVersion("1.0.2.0")]

internal static class Launcher
{
    [STAThread]
    private static int Main()
    {
        try
        {
            string exe  = Process.GetCurrentProcess().MainModule.FileName;
            string root = Path.GetDirectoryName(exe);

            Assembly asm = Assembly.GetExecutingAssembly();
            string resName = null;
            foreach (string n in asm.GetManifestResourceNames())
            {
                if (n.EndsWith("SteamClone.ps1", StringComparison.OrdinalIgnoreCase)) { resName = n; break; }
            }
            if (resName == null) throw new InvalidOperationException("Embedded SteamClone.ps1 is missing.");

            string dir = Path.Combine(Path.GetTempPath(), "SteamClone", "launcher");
            Directory.CreateDirectory(dir);
            string script = Path.Combine(dir, "SteamClone.ps1");
            using (Stream s = asm.GetManifestResourceStream(resName))
            using (FileStream f = new FileStream(script, FileMode.Create, FileAccess.Write, FileShare.Read))
            {
                s.CopyTo(f);
            }

            string win = Environment.GetEnvironmentVariable("WINDIR");
            if (string.IsNullOrEmpty(win)) win = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
            string ps = Path.Combine(win, "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
            if (!File.Exists(ps)) throw new FileNotFoundException("Windows PowerShell 5.1 not found.", ps);

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName  = ps;
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\"";
            psi.UseShellExecute = false;
            psi.CreateNoWindow  = true;
            psi.WindowStyle     = ProcessWindowStyle.Hidden;
            // Consumed by SteamClone.ps1 (exe mode)
            psi.EnvironmentVariables["STEAMCLONE_ROOT"] = root;
            psi.EnvironmentVariables["STEAMCLONE_EXE"]  = exe;

            using (Process p = Process.Start(psi))
            {
                if (p != null) p.WaitForExit();
            }
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show("SteamClonePortable failed to start:\n" + ex.Message,
                            "SteamClonePortable", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
