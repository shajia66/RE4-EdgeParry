// Build alongside Launcher.cs as /target:exe /main:EdgeParry.LauncherTest
// with the same references and embedded Lua script. Runs in a new mock folder.
using System;
using System.IO;
using System.Drawing;
using System.Drawing.Imaging;
using System.Windows.Forms;

namespace EdgeParry
{
    internal static class LauncherTest
    {
        static int passed;
        static void Check(bool value, string label)
        {
            if (!value) throw new Exception("Failed " + label);
            Console.WriteLine("OK " + label);
            passed++;
        }
        static void Reject(Action a, string label)
        {
            bool bad = false;
            try { a(); } catch (IOException) { bad = true; }
            Check(bad,label);
        }
        static void Render(string root, string output, float scale, bool running = false)
        {
            using (var w = new PanelWindow(root,scale,delegate { return running; }))
            using (var img = new Bitmap(w.Width,w.Height))
            {
                foreach (Control c in w.Controls) { IntPtr hwnd = c.Handle; }
                w.DrawToBitmap(img,new Rectangle(0,0,w.Width,w.Height));
                // Forms that were never made visible omit child controls from WM_PRINT.
                Point client = w.PointToScreen(Point.Empty);
                foreach (Control c in w.Controls)
                {
                    var bounds = c.Bounds;
                    bounds.Offset(client.X - w.Left, client.Y - w.Top);
                    c.DrawToBitmap(img,bounds);
                }
                img.Save(output,ImageFormat.Png);
            }
            Check(File.Exists(output),"offscreen " + scale + "x");
        }
        static void Upgrade(Setup app,string root,string live,string off,string fw,string fixture,byte[] original,string version)
        {
            if (!File.Exists(fixture)) throw new IOException("Missing fixture " + version);
            byte[] legacy = File.ReadAllBytes(fixture);
            File.WriteAllBytes(live,legacy);
            Snapshot v = app.Inspect(root);
            Check(v.LegacyVersion == version && v.Active && v.CanChange,"known " + version + " active");
            string prefix = "EdgeParry-v" + version;
            string backup = Path.Combine(fw,prefix + ".lua.bak");
            var busy = new Setup(delegate { return true; });
            Reject(delegate { busy.Change(root,true,null); },"running game prevents " + version + " upgrade");
            Check(!File.Exists(backup) && app.Inspect(root).LegacyVersion==version,"no changes during play");
            app.Change(root,true,null);
            v=app.Inspect(root);
            Check(!v.Legacy && v.Active && v.CanChange && File.Exists(backup),"upgrade active " + version + " to 1.3.1");
            Check(Convert.ToBase64String(File.ReadAllBytes(backup))==Convert.ToBase64String(legacy),"backup is exact");
            if (version=="1.2" || version=="1.3")
            {
                Reject(delegate {busy.RestorePrior(root,version);},"block rollback during play");
                app.RestorePrior(root,version);
                Check(app.Inspect(root).LegacyVersion==version && File.Exists(backup),"restore "+version+" without consuming backup");
                string[] saved=Directory.GetFiles(fw,"EdgeParry-v1.3.1-*.lua.bak");
                Check(saved.Length==(version=="1.2" ? 1 : 2) && Array.TrueForAll(saved,f=>Convert.ToBase64String(File.ReadAllBytes(f))==Convert.ToBase64String(original)),"rollback preserves 1.3.1 exactly");
                File.WriteAllBytes(live,original);
            }
            File.WriteAllText(backup,"leave this backup alone");
            if (version=="1.2" || version=="1.3") Reject(delegate {app.RestorePrior(root,version);},"reject modified rollback backup");
            app.Change(root,false,null);
            File.WriteAllBytes(off,legacy);
            v=app.Inspect(root);
            Check(v.LegacyVersion == version && !v.Active && v.Dormant && v.CanChange,"known " + version + " dormant");
            app.Change(root,true,null);
            Check(!File.Exists(off) && Convert.ToBase64String(original)==Convert.ToBase64String(File.ReadAllBytes(live)),"upgrade and enable");
            string[] alternates = Directory.GetFiles(fw,prefix+"-*.lua.bak");
            Check(File.ReadAllText(backup)=="leave this backup alone" && alternates.Length==1 &&
                Convert.ToBase64String(File.ReadAllBytes(alternates[0]))==Convert.ToBase64String(legacy),"retain existing backup");
            legacy[0]^=1;
            File.WriteAllBytes(live,legacy);
            Reject(delegate {app.Change(root,true,null);},"one byte change refuses upgrade");
            Check(File.ReadAllBytes(live)[0]==legacy[0] && Directory.GetFiles(fw,"*.tmp").Length==0,"retain modified " + version);
            File.WriteAllBytes(live,original);
        }
        [STAThread] static void Main(string[] args)
        {
            Program.SetProcessDPIAware();
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            string scratch = Path.GetDirectoryName(typeof(LauncherTest).Assembly.Location);
            string root = Path.Combine(scratch,"mock-" + Guid.NewGuid().ToString("N").Substring(0,8));
            string fw = Path.Combine(root,"reframework");
            string live = Path.Combine(fw,"autorun","EdgeParry.lua");
            string off = Path.Combine(fw,"EdgeParry.lua.off");
            string data = Path.Combine(fw,"data","EdgeParry_status.json");
            var app = new Setup(delegate { return false; });
            Check(!app.Inspect(root).CanChange,"missing path");
            Directory.CreateDirectory(root);
            File.WriteAllText(Path.Combine(root,"re4.exe"),"This is only a placeholder.");
            Reject(delegate { app.Change(root,true,null); },"missing framework");
            File.WriteAllText(Path.Combine(root,"dinput8.dll"),"This is only a placeholder.");
            Check(!app.Inspect(root).CanChange,"missing autorun");
            Directory.CreateDirectory(Path.GetDirectoryName(live));
            Directory.CreateDirectory(Path.GetDirectoryName(data));
            var before = app.Inspect(root);
            Check(before.CanChange && !before.Active && before.Last == null && !File.Exists(live),"inspection does not install");
            app.Change(root,true,null);
            Check(app.Inspect(root).Active && File.Exists(live) && !File.Exists(off),"install");
            byte[] original = File.ReadAllBytes(live);
            app.Change(root,true,null);
            Check(app.Inspect(root).Active && Directory.GetFiles(fw,"*.tmp").Length == 0,"idempotent enable, no pending files");
            app.Change(root,false,null);
            Check(!File.Exists(live) && File.Exists(off) && app.Inspect(root).Dormant,"suspend");
            app.Change(root,true,null);
            Check(app.Inspect(root).Active && !File.Exists(off),"resume");
            File.WriteAllText(live,"third party");
            Reject(delegate { app.Change(root,false,null); },"preserve modified live file");
            Check(File.ReadAllText(live)=="third party","modified file intact");
            File.WriteAllBytes(live,original);
            File.WriteAllText(off,"third party");
            Reject(delegate { app.Change(root,false,null); },"preserve unknown destination");
            File.WriteAllBytes(off,original);
            Reject(delegate { app.Change(root,false,null); },"preserve simultaneous copies");
            File.Move(off,Path.Combine(root,"copy.lua.off"));
            app.Change(root,false,null);
            string other = Path.Combine(fw,"autorun","auto_parry.lua");
            File.WriteAllText(other,"-- other script");
            Check(app.Inspect(root).Conflict=="auto_parry.lua","detect competing script");
            Reject(delegate { app.Change(root,true,null); },"second check for new conflicts");
            app.Change(root,true,"auto_parry.lua");
            Check(app.Inspect(root).Active && File.ReadAllText(other)=="-- other script","explicit conflict confirmation");
            File.Move(other,Path.Combine(root,"another.lua.off"));
            string fixture = args.Length==0 ? Path.Combine(scratch,"..","v1","EdgeParry.lua") : args[0];
            Upgrade(app,root,live,off,fw,fixture,original,"1.0");
            string v11 = args.Length<2 ? Path.Combine(scratch,"..","package-1.1","EdgeParry.lua") : args[1];
            Upgrade(app,root,live,off,fw,v11,original,"1.1");
            Upgrade(app,root,live,off,fw,Path.Combine(scratch,"..","package-1.2","EdgeParry.lua"),original,"1.2");
            File.WriteAllText(data,"{\"state\":\"ready\",\"version\":\"1.3\",\"ambiguousResponses\":3,\"lateResponses\":2,\"projectileUpgrades\":1}");
            Upgrade(app,root,live,off,fw,Path.Combine(scratch,"..","package-1.3","EdgeParry.lua"),original,"1.3");
            var stats=app.Inspect(root).Last;
            Check(stats.VersionLabel=="1.3 旧版" && stats.Ambiguous==3 && stats.Late==2 && stats.Upgrades==1,"1.3 counters");
            File.WriteAllText(data,"{\"state\":\"ready\",\"attempts\":10,\"perfect\":9,\"detail\":\"OK\"}");
            Report r = app.Inspect(root).Last;
            Check(r.Detail == "OK" && r.Attempts == 10 && r.Perfect == 9,"report fields");
            File.WriteAllText(data,"{\"state\":\"ready\",\"version\":\"1.3.1\",\"strict\":true,\"krauser\":true,\"krauserSignals\":24,\"krauserAttempts\":5,\"krauserResponses\":3}");
            var k=app.Inspect(root).Last;
            Check(k.VersionLabel=="1.3.1" && !k.OldRecord && k.Timing.Contains("克劳萨") && k.KnifeSummary.Contains("尝试 5") && k.KnifeSummary.Contains("响应 3"),"1.3.1 Krauser stats");
            using (var icon = Art.AppIcon())
            using (var stream = File.Create(Path.Combine(scratch,"EdgeParry.ico"))) icon.Save(stream);
            File.WriteAllText(data,"{\"state\":\"ready\",\"version\":\"1.0\",\"strict\":true,\"attempts\":18,\"confirmed\":15,\"projectileAttempts\":2,\"projectileResponses\":1}");
            r=app.Inspect(root).Last;
            Check(r.VersionLabel.Contains("1.0") && r.ProjectileSummary=="" && r.Timing.Contains("完美"),"label 1.0 and hide projectile data");
            Render(root,Path.Combine(scratch,"legacy-record.png"),1.25f);
            File.WriteAllText(data,"{\"state\":\"ready\",\"version\":\"1.1\",\"attempts\":12,\"confirmed\":9,\"strict\":true,\"ranged\":true,\"projectileAttempts\":4,\"projectileResponses\":3,\"projectileSignals\":109}");
            r=app.Inspect(root).Last;
            Check(r.VersionLabel=="1.1 旧版" && r.SaddlerSummary=="" && r.Ranged==true && r.Strict==true && r.ProjectileSummary.Contains("尝试 4") &&
                r.ProjectileSummary.Contains("响应 3") && r.ProjectileSummary.Contains("信号 109"),"1.1 projectile stats");
            Check(r.Timing.Contains("远程也允许"),"1.1 default timing");
            r.Ranged=false; Check(r.Timing=="仅在完美时机尝试","1.1 strict mode");
            r.Strict=false; Check(r.Timing.Contains("均允许"),"1.1 relaxed mode");
            r.ProjectileAttempts=null; Check(r.ProjectileSummary=="","partial report hides incomplete stats");
            Render(root,Path.Combine(scratch,"active-legacy.png"),1.0f,true);
            File.WriteAllText(data,"{\"state\":\"ready\",\"version\":\"1.2\",\"attempts\":32,\"confirmed\":17,\"strict\":true,\"ranged\":true,\"projectileAttempts\":9,\"projectileResponses\":5,\"projectileSignals\":142,\"saddler\":true,\"saddlerAttempts\":8,\"saddlerResponses\":4,\"saddlerSignals\":101}");
            r=app.Inspect(root).Last;
            Check(r.VersionLabel=="1.2 旧版" && r.OldRecord && r.Saddler==true && r.SaddlerSummary.Contains("尝试 8") &&
                r.SaddlerSummary.Contains("响应 4") && r.SaddlerSummary.Contains("信号 101"),"1.2 Saddler stats");
            Check(r.ProjectileSummary.Contains("尝试 9") && r.ProjectileSummary.Contains("响应 5") && r.ProjectileSummary.Contains("信号 142"),"1.2 projectile stats");
            Check(r.Timing.Contains("萨德勒和远程"),"1.2 default timing");
            r.Ranged=false; Check(r.Timing.Contains("仅萨德勒"),"1.2 Saddler assist only");
            r.Saddler=false; Check(r.Timing=="仅在完美时机尝试","1.2 both overrides off");
            r.Ranged=true; Check(r.Timing.Contains("远程也允许"),"1.2 projectile override only");
            r.Strict=false; Check(r.Timing.Contains("均允许"),"1.2 relaxed mode");
            r.SaddlerSignals=-1; Check(!r.SaddlerSummary.Contains("-1"),"ignore invalid signal count");
            r.SaddlerResponses=null; Check(r.SaddlerSummary=="","partial report hides incomplete Saddler stats");
            Render(root,Path.Combine(scratch,"enabled.png"),1.5f);
            File.WriteAllText(data,"{\"state\":\"ready\",\"attempts\":55,\"perfect\":-1}");
            Check(!app.Inspect(root).Last.Summary.Contains("-1"),"unavailable perfect count");
            File.WriteAllText(data,"{\"state\":\"unsupported\",\"detail\":\"not ready\"}");
            Check(app.Inspect(root).Last.State=="unsupported","unsupported version");
            File.WriteAllText(data,"{\"state\":\"error\"}");
            Check(app.Inspect(root).Last.State=="error","script error");
            File.WriteAllText(data,"{");
            Check(app.Inspect(root).Last.State=="unreadable" && app.Inspect(root).CanChange,"torn file");
            File.WriteAllText(data,new string('x',66000));
            Check(app.Inspect(root).Last.State=="unreadable","oversized file");
            File.Move(data,Path.Combine(root,"test-report.txt"));
            app.Change(root,false,null);
            Render(root,Path.Combine(scratch,"disabled.png"),1.0f);
            Render(Path.Combine(scratch,"nonexistent","RE4"),Path.Combine(scratch,"missing.png"),1.25f);
            Console.WriteLine("PASS: " + passed);
        }
    }
}
