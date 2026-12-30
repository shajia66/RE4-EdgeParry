// Build with .NET Framework 4.x csc /codepage:65001 /target:winexe /platform:x64
// /r:System.Runtime.Serialization.dll /resource:EdgeParry.lua,edge.lua /win32icon:EdgeParry.ico
using System;
using System.IO;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;
using System.Security.Cryptography;
using System.Windows.Forms;

[assembly: AssemblyTitle("瞬刃 · RE4 自动弹刀")]
[assembly: AssemblyProduct("瞬刃 · RE4 自动弹刀")]
[assembly: AssemblyVersion("1.3.1.0")]

namespace EdgeParry
{
    [DataContract]
    internal sealed class Report
    {
        [DataMember(Name="state", IsRequired=true)] public string State;
        [DataMember(Name="attempts")] public int? Attempts { get; set; }
        [DataMember(Name="perfect")] public int? Perfect { get; set; }
        [DataMember(Name="confirmed")] public int? Confirmed { get; set; }
        [DataMember(Name="enabled")] public bool? Enabled { get; set; }
        [DataMember(Name="strict")] public bool? Strict { get; set; }
        [DataMember(Name="version")] public string Version { get; set; }
        [DataMember(Name="ranged")] public bool? Ranged { get; set; }
        [DataMember(Name="projectileAttempts")] public int? ProjectileAttempts { get; set; }
        [DataMember(Name="projectileResponses")] public int? ProjectileResponses { get; set; }
        [DataMember(Name="projectileSignals")] public int? ProjectileSignals { get; set; }
        [DataMember(Name="saddler")] public bool? Saddler { get; set; }
        [DataMember(Name="saddlerAttempts")] public int? SaddlerAttempts { get; set; }
        [DataMember(Name="saddlerResponses")] public int? SaddlerResponses { get; set; }
        [DataMember(Name="saddlerSignals")] public int? SaddlerSignals { get; set; }
        [DataMember(Name="detail")] public string Detail;
        public DateTime Recorded;
        [DataMember(Name="ambiguousResponses")] public int? Ambiguous;
        [DataMember(Name="lateResponses")] public int? Late;
        [DataMember(Name="projectileUpgrades")] public int? Upgrades;
        [DataMember(Name="krauser")] public bool? Krauser;
        [DataMember(Name="krauserAttempts")] public int? KrauserAttempts;
        [DataMember(Name="krauserSignals")] public int? KrauserSignals;
        [DataMember(Name="krauserResponses")] public int? KrauserResponses;
        public string KnifeSummary
        {
            get { return Version=="1.3.1" ? AttackSummary("人形克劳萨",KrauserAttempts,KrauserResponses,KrauserSignals) : ""; }
        }
        public bool HasBossStats { get { return Version=="1.2" || Version=="1.3" || Version=="1.3.1"; } }
        public bool OldRecord { get { return Version == "1.0" || Version == "1.1" || Version == "1.2" || Version == "1.3"; } }
        public string VersionLabel
        {
            get { return Version == "1.3.1" ? Version : OldRecord ? Version + " 旧版" : ""; }
        }
        string AttackSummary(string title, int? attempts, int? responses, int? signals)
        {
            if (State != "ready" || !attempts.HasValue || !responses.HasValue ||
                attempts < 0 || responses < 0) return "";
            string t = title + "    尝试 " + attempts + " 次    招架响应 " + responses + " 次";
            if (signals.HasValue && signals >= 0) t += "    信号 " + signals + " 次";
            return t;
        }
        public string ProjectileSummary
        {
            get
            {
                if (Version != "1.1" && Version != "1.2" && Version != "1.3" && Version != "1.3.1") return "";
                return AttackSummary("远程攻击",ProjectileAttempts,ProjectileResponses,ProjectileSignals);
            }
        }
        public string SaddlerSummary
        {
            get { return HasBossStats ? AttackSummary("萨德勒战",SaddlerAttempts,SaddlerResponses,SaddlerSignals) : ""; }
        }
        public string Timing
        {
            get
            {
                if (!Strict.HasValue) return "";
                if (!Strict.Value) return "近战和远程均允许普通格挡";
                if (Krauser==true)
                {
                    string assists="人形克劳萨" + (Saddler==true ? "、萨德勒" : "") + (Ranged==true ? "、远程" : "");
                    return assists+"允许普通格挡，其余只尝试完美弹刀";
                }
                if (HasBossStats && Saddler == true)
                    return Ranged == true ? "萨德勒和远程攻击允许普通格挡，其他攻击仅尝试完美弹刀"
                                          : "仅萨德勒允许普通格挡，其他攻击只尝试完美弹刀";
                if ((Version == "1.1" || HasBossStats) && Ranged == true) return "近战仅尝试完美弹刀，远程也允许普通格挡";
                return "仅在完美时机尝试";
            }
        }
        public string Summary
        {
            get
            {
                if (State == "unsupported") return "当前游戏接口不兼容";
                if (State == "error") return "脚本运行出错";
                if (State != "ready") return "诊断记录无法读取";
                string t = "脚本就绪";
                if (Enabled == false) t = "本次已暂停";
                if (Attempts.HasValue && Attempts >= 0) t += "    尝试 " + Attempts + " 次";
                if (Confirmed.HasValue && Confirmed >= 0) t += "    招架响应 " + Confirmed + " 次";
                if (Perfect.HasValue && Perfect >= 0) t += "    完美 " + Perfect + " 次";
                return t;
            }
        }
        public static Report Read(string framework)
        {
            try
            {
                string dir = Path.Combine(framework, "data");
                string path = Path.Combine(dir, "EdgeParry_status.json");
                if (!File.Exists(path) || Setup.Link(dir) || Setup.Link(path)) return null;
                using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                {
                    if (file.Length > 65536) throw new InvalidDataException();
                    var r = (Report)new DataContractJsonSerializer(typeof(Report)).ReadObject(file);
                    if (r == null || (r.State != "ready" && r.State != "unsupported" && r.State != "error"))
                        throw new InvalidDataException();
                    r.Recorded = File.GetLastWriteTime(path);
                    r.Detail = (r.Detail ?? "").Replace('\0', ' ').Trim();
                    if (r.Detail.Length > 500) r.Detail = r.Detail.Substring(0, 500) + "…";
                    return r;
                }
            }
            catch { return new Report { State = "unreadable", Detail = "记录可能正在写入，稍后可重新查看。" }; }
        }
    }

    internal sealed class Snapshot
    {
        public string Root, Framework, Live, Off;
        public bool Active, Dormant, Running, HasFramework;
        public string LegacyVersion;
        public bool Legacy { get { return LegacyVersion != null; } }
        public string Issue, Conflict;
        public Report Last;
        public bool CanChange { get { return !Running && Issue == null; } }
    }

    internal sealed class Setup
    {
        internal const string DefaultGame = @"D:\SteamLibrary\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4";
        const string Version10Hash = "7AEA9C395E90259E3254A3B9AC410ABD0F63F17D11476267EB20D4C22330BDA3";
        const string Version11Hash = "5C21FCC383EF77C282FAAF8EF6D65A625E6BCAF4183672E3DC1D6231F0876A0B";
        readonly byte[] script;
        readonly Func<bool> gameRunning;
        internal Setup(Func<bool> running = null)
        {
            gameRunning = running ?? IsRunning;
            using (Stream res = Assembly.GetExecutingAssembly().GetManifestResourceStream("edge.lua"))
            {
                if (res == null || res.Length == 0 || res.Length > 1024*1024)
                    throw new InvalidDataException("程序内的弹刀脚本无效。");
                using (BinaryReader reader = new BinaryReader(res))
                    script = reader.ReadBytes((int)res.Length);
            }
        }
        internal static bool Link(string p)
        {
            return (File.GetAttributes(p) & FileAttributes.ReparsePoint) != 0;
        }
        static bool IsRunning()
        {
            Process[] instances = Process.GetProcessesByName("re4");
            foreach (Process p in instances) p.Dispose();
            return instances.Length != 0;
        }
        enum Edition { Missing, Current, V10, V11, V12, V13 }
        static string LegacyVersion(Edition e)
        {
            return e == Edition.V10 ? "1.0" : e == Edition.V11 ? "1.1" : e == Edition.V12 ? "1.2" : e == Edition.V13 ? "1.3" : null;
        }
        Edition Identify(string file)
        {
            if (Directory.Exists(file)) throw new IOException("同名目录占用位置，请先检查 " + Path.GetFileName(file));
            if (!File.Exists(file)) return Edition.Missing;
            if (Link(file)) throw new IOException("同名文件是链接，已保留原文件。");
            using (FileStream f = File.OpenRead(file))
            {
                if (f.Length == script.Length)
                {
                    int i = 0;
                    while (i < script.Length && f.ReadByte() == script[i]) i++;
                    if (i == script.Length) return Edition.Current;
                }
                if (f.Length == 9161 || f.Length == 15623 || f.Length == 24448 || f.Length == 27139)
                {
                    f.Position = 0;
                    using (var sha = SHA256.Create())
                    {
                        string hash = BitConverter.ToString(sha.ComputeHash(f)).Replace("-","");
                        if (hash == Version10Hash) return Edition.V10;
                        if (hash == "7D646EDCC06587FB8A69A37FF5F0F433C78F0C3D3FB1A111557286B8A50E4E93") return Edition.V12;
                        if (hash == "0B655264B54A5D8E7F8828BF91F38855151FA2F4EC1B71E34A694DFA9979246A") return Edition.V13;
                        if (hash == Version11Hash) return Edition.V11;
                    }
                }
            }
            throw new IOException("已保留内容不同的 " + Path.GetFileName(file) + "，请先备份并移走。");
        }
        static bool OtherParry(string path)
        {
            string n = Path.GetFileNameWithoutExtension(path).ToLowerInvariant().Replace("_", "").Replace("-", "").Replace(" ", "");
            return n.Contains("parry") || n.Contains("autoguard") || n.Contains("autoblock") ||
                   n.Contains("弹刀") || n.Contains("弹反") || n.Contains("格挡") || n.Contains("招架");
        }
        internal Snapshot Inspect(string root)
        {
            var s = new Snapshot { Root = root };
            try
            {
                s.Root = Path.GetFullPath(root);
                s.Running = gameRunning();
                s.Framework = Path.Combine(s.Root, "reframework");
                string autorun = Path.Combine(s.Framework, "autorun");
                s.Live = Path.Combine(autorun, "EdgeParry.lua");
                s.Off = Path.Combine(s.Framework, "EdgeParry.lua.off");
                if (!File.Exists(Path.Combine(s.Root, "re4.exe")))
                    throw new IOException("请点“更换目录”，选择游戏目录中的 re4.exe。");
                if (!File.Exists(Path.Combine(s.Root, "dinput8.dll")) || !Directory.Exists(autorun))
                    throw new IOException("未找到完整的 REFramework，请先安装并运行一次游戏。");
                if (Link(s.Framework) || Link(autorun))
                    throw new IOException("脚本目录是链接，为防止改动其他目录已暂停操作。");
                s.HasFramework = true;
                s.Last = Report.Read(s.Framework);
                Edition live = Identify(s.Live), off = Identify(s.Off);
                s.Active = live != Edition.Missing;
                s.Dormant = off != Edition.Missing;
                s.LegacyVersion = LegacyVersion(s.Active ? live : off);
                if (s.Active && s.Dormant)
                    throw new IOException("启用和停用文件同时存在，请备份并移走其中一个。");
                foreach (string candidate in Directory.GetFiles(autorun, "*.lua"))
                    if (!String.Equals(candidate, s.Live, StringComparison.OrdinalIgnoreCase) && OtherParry(candidate))
                    {
                        s.Conflict = Path.GetFileName(candidate);
                        break;
                    }
            }
            catch (Exception e) { s.Issue = e.Message; }
            return s;
        }
        internal void RestorePrior(string root, string version)
        {
            var v=Inspect(root);
            if (!v.CanChange || !v.Active || v.Legacy || v.Conflict!=null)
                throw new IOException("请退出游戏并确认当前仅启用瞬刃 1.3.1。");
            if (version!="1.3" && version!="1.2") throw new IOException("不支持的版本。");
            var backup=Path.Combine(v.Framework,"EdgeParry-v"+version+".lua.bak");
            if (LegacyVersion(Identify(backup))!=version) throw new IOException("没有找到匹配的原版备份。");
            string key=Guid.NewGuid().ToString("N");
            var stage=Path.Combine(v.Framework,key+".tmp");
            var keep=Path.Combine(v.Framework,"EdgeParry-v1.3.1-"+key+".lua.bak");
            File.Copy(backup,stage,false);
            try
            {
                if (LegacyVersion(Identify(stage))!=version || Identify(v.Live)!=Edition.Current || gameRunning())
                    throw new IOException("状态已改变，已取消回退。");
                File.Move(v.Live,keep);
                try
                {
                    if (Identify(keep)!=Edition.Current || gameRunning())
                        throw new IOException("游戏或脚本已改变。");
                    File.Move(stage,v.Live);
                }
                catch
                {
                    try { File.Move(keep,v.Live); }
                    catch { throw new IOException("请手动恢复 " + keep); }
                    throw;
                }
            }
            finally { if (File.Exists(stage)) File.Delete(stage); }
        }
        internal void Change(string root, bool enable, string confirmedConflict)
        {
            var now = Inspect(root);
            if (now.Issue != null) throw new IOException(now.Issue);
            if (now.Running) throw new IOException("请先退出《生化危机 4 重制版》。");
            if (now.Active == enable && !(enable && now.Legacy)) return;
            if (enable && now.Conflict != confirmedConflict)
                throw new IOException("其他弹刀脚本发生了变化，请检查后重试。");
            if (!enable) File.Move(now.Live, now.Off);
            else if (now.Dormant && !now.Legacy) File.Move(now.Off, now.Live);
            else
            {
                // Stage on the same volume, outside autorun. File.Move never replaces a destination.
                string pending = Path.Combine(now.Framework, "EdgeParry-" + Guid.NewGuid().ToString("N") + ".tmp");
                bool created = false;
                try
                {
                    using (FileStream f = new FileStream(pending, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    {
                        created = true;
                        f.Write(script, 0, script.Length);
                        f.Flush(true);
                    }
                    if (gameRunning()) throw new IOException("游戏正在运行，已取消启用。");
                    if (now.Legacy)
                    {
                        string prior = now.Active ? now.Live : now.Off;
                        string prefix = "EdgeParry-v" + now.LegacyVersion;
                        string backup = Path.Combine(now.Framework, prefix + ".lua.bak");
                        if (File.Exists(backup) || Directory.Exists(backup))
                            backup = Path.Combine(now.Framework, prefix + "-" + Guid.NewGuid().ToString("N") + ".lua.bak");
                        if (LegacyVersion(Identify(prior)) != now.LegacyVersion) throw new IOException("旧脚本发生变化，请重新检查。");
                        File.Move(prior, backup);
                        try
                        {
                            if (LegacyVersion(Identify(backup)) != now.LegacyVersion || gameRunning())
                                throw new IOException("游戏或脚本状态发生变化，升级已取消。");
                            File.Move(pending, now.Live);
                        }
                        catch
                        {
                            try { File.Move(backup,prior); }
                            catch (Exception) { throw new IOException("升级未完成。原文件已保留在 " + backup); }
                            throw;
                        }
                    }
                    else File.Move(pending, now.Live);
                    created = false;
                }
                finally
                {
                    if (created) try { File.Delete(pending); } catch (IOException) { }
                }
            }
            Snapshot check = Inspect(root);
            if (check.Issue != null || check.Active != enable || (enable && check.Legacy))
                throw new IOException(check.Issue ?? "文件状态发生变化，请重新检查。");
        }
    }

    internal static class Art
    {
        public static readonly Color Base = Color.FromArgb(21,23,27), Main = Color.FromArgb(244,244,241),
            Muted = Color.FromArgb(167,173,181), Border = Color.FromArgb(54,58,65),
            Button = Color.FromArgb(41,45,52), Accent = Color.FromArgb(255,123,94),
            Ok = Color.FromArgb(123,223,176), Warn = Color.FromArgb(255,194,113);
        internal static void Round(Graphics g, float x, float y, float w, float h, float radius, Color fill, Color outline)
        {
            using (GraphicsPath p = new GraphicsPath())
            {
                float d = 2*radius;
                p.AddArc(x,y,d,d,180,90);
                p.AddArc(x+w-d,y,d,d,270,90);
                p.AddArc(x+w-d,y+h-d,d,d,0,90);
                p.AddArc(x,y+h-d,d,d,90,90);
                p.CloseFigure();
                using (var b = new SolidBrush(fill)) g.FillPath(b,p);
                if (outline.A > 0) using (var pen = new Pen(outline)) g.DrawPath(pen,p);
            }
        }
        internal static void Text(Graphics g, string s, float x, float y, float w, float h, float size, Color c,
            bool bold = false, bool center = false, bool path = false)
        {
            using (var font = new Font(path ? "Consolas" : "Microsoft YaHei UI", size, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel))
            using (var brush = new SolidBrush(c))
            using (var fmt = new StringFormat(StringFormat.GenericTypographic))
            {
                fmt.Alignment = center ? StringAlignment.Center : StringAlignment.Near;
                fmt.LineAlignment = StringAlignment.Center;
                fmt.FormatFlags = StringFormatFlags.NoWrap;
                fmt.Trimming = path ? StringTrimming.EllipsisPath : StringTrimming.EllipsisCharacter;
                g.DrawString(s ?? "", font, brush, new RectangleF(x,y,w,h), fmt);
            }
        }
        internal static void Mark(Graphics g, float x, float y, float size)
        {
            var state = g.Save();
            g.TranslateTransform(x,y);
            g.ScaleTransform(size / 40f, size / 40f);
            using (var bright = new SolidBrush(Accent))
            using (var dim = new SolidBrush(Color.FromArgb(185,72,55)))
            {
                g.FillPolygon(bright, new [] {new Point(1,37),new Point(17,9),new Point(34,2),new Point(18,26)});
                g.FillPolygon(dim, new [] {new Point(13,37),new Point(30,15),new Point(39,11),new Point(27,31)});
            }
            g.Restore(state);
        }
        [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr icon);
        internal static Icon AppIcon()
        {
            using (Bitmap bmp = new Bitmap(64,64))
            {
                using (Graphics g = Graphics.FromImage(bmp))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    Round(g,1,1,62,62,14,Base,Border);
                    Mark(g,7,7,50);
                }
                IntPtr raw = bmp.GetHicon();
                try { using (Icon i = Icon.FromHandle(raw)) return (Icon)i.Clone(); }
                finally { DestroyIcon(raw); }
            }
        }
    }

    internal sealed class ActionButton : Button
    {
        readonly float scale;
        bool hover, pressed;
        internal bool Primary;
        internal ActionButton(string caption, float dpi)
        {
            scale = dpi;
            Text = caption;
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            BackColor = Art.Base;
            Cursor = Cursors.Hand;
            DoubleBuffered = true;
            SetStyle(ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
        }
        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover = pressed = false; Invalidate(); }
        protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); pressed = true; Invalidate(); }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); pressed = false; Invalidate(); }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            g.ScaleTransform(scale,scale);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            float w = Width / scale, h = Height / scale;
            Color fill = Primary && Enabled ? Art.Accent : Art.Button;
            if (Enabled && hover) fill = pressed ? ControlPaint.Dark(fill,0.08f) : ControlPaint.Light(fill,0.12f);
            Color outline = Focused && ShowFocusCues ? Art.Main : (Primary && Enabled ? fill : Art.Border);
            Art.Round(g,1,1,w-2,h-2,7,fill,outline);
            Art.Text(g,Text,1,0,w-2,h,h>40?15:13,Enabled ? (Primary ? Art.Base : Art.Main) : Art.Muted,h>40,true);
        }
    }

    internal sealed class PanelWindow : Form
    {
        const string Title = "瞬刃 · RE4 自动弹刀 1.3.1";
        const int W = 644, H = 440;
        readonly Setup setup;
        readonly float scale;
        readonly ActionButton toggle, browse, details, rollback;
        readonly Timer timer = new Timer();
        readonly ToolTip tip = new ToolTip();
        Snapshot view;
        string folder, priorVersion;
        int Px(int x) { return (int)Math.Round(x * scale); }
        ActionButton AddButton(string label, int x, int y, int w, int h, EventHandler click)
        {
            var b = new ActionButton(label, scale);
            b.SetBounds(Px(x),Px(y),Px(w),Px(h));
            b.Click += click;
            Controls.Add(b);
            return b;
        }
        internal PanelWindow(string path, float forcedScale, Func<bool> running = null)
        {
            setup = new Setup(running);
            folder = path;
            AutoScaleMode = AutoScaleMode.None;
            using (var g = Graphics.FromHwnd(IntPtr.Zero))
                scale = forcedScale > 0 ? forcedScale : Math.Max(0.78f, Math.Min(g.DpiX / 96f,
                    Math.Min((Screen.PrimaryScreen.WorkingArea.Width-24f)/W, (Screen.PrimaryScreen.WorkingArea.Height-70f)/H)));
            DoubleBuffered = true;
            Text = Title;
            Icon = Art.AppIcon();
            BackColor = Art.Base;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(Px(W),Px(H));
            toggle = AddButton("启用自动弹刀",464,96,152,48,ChangeClicked);
            browse = AddButton("更换目录",516,198,100,39,Choose);
            rollback = AddButton("回退 1.2",385,19,110,39,delegate {
                if (MessageBox.Show(this,"保留当前脚本备份，恢复原版 "+priorVersion+"？",Title,MessageBoxButtons.YesNo)!=DialogResult.Yes) return;
                try { setup.RestorePrior(folder,priorVersion); }
                catch (Exception ex) { MessageBox.Show(this,ex.Message,Title); }
                RefreshState();
            });
            details = AddButton("查看详情",516,351,100,38,ShowDetails);
            RefreshState();
            timer.Interval = 2200;
            timer.Tick += delegate { if (WindowState != FormWindowState.Minimized && ContainsFocus) RefreshState(); };
            Activated += delegate { RefreshState(); timer.Start(); };
            Deactivate += delegate { timer.Stop(); };
            FormClosed += delegate { timer.Dispose(); tip.Dispose(); };
        }
        void Choose(object sender, EventArgs args)
        {
            using (var dlg = new OpenFileDialog())
            {
                dlg.Title = "选择安装目录中的 re4.exe";
                dlg.Filter = "RE4 游戏程序 (re4.exe)|re4.exe";
                dlg.CheckFileExists = true;
                dlg.RestoreDirectory = true;
                if (Directory.Exists(folder)) dlg.InitialDirectory = folder;
                if (dlg.ShowDialog(this) != DialogResult.OK) return;
                if (!String.Equals(Path.GetFileName(dlg.FileName),"re4.exe",StringComparison.OrdinalIgnoreCase))
                {
                    MessageBox.Show(this,"请选择文件名为 re4.exe 的游戏程序。",Title);
                    return;
                }
                folder = Path.GetDirectoryName(dlg.FileName);
                RefreshState();
            }
        }
        void RefreshState()
        {
            view = setup.Inspect(folder);
            toggle.Text = view.Legacy ? (view.Active ? "升级到 1.3.1" : "升级并启用") : view.Active ? "停用自动弹刀" : "启用自动弹刀";
            toggle.Primary = !view.Active || view.Legacy;
            priorVersion = view.Framework!=null && File.Exists(Path.Combine(view.Framework,"EdgeParry-v1.3.lua.bak")) ? "1.3" : "1.2";
            rollback.Text="回退 "+priorVersion;
            rollback.Visible = view.Active && !view.Legacy && view.Issue==null &&
                File.Exists(Path.Combine(view.Framework,"EdgeParry-v"+priorVersion+".lua.bak"));
            rollback.Enabled = view.CanChange && view.Conflict==null;
            toggle.Enabled = view.CanChange;
            details.Text = view.Last == null && view.Issue == null && view.Conflict == null ? "使用说明" : "查看详情";
            tip.SetToolTip(browse, folder);
            toggle.Invalidate();
            Invalidate();
        }
        void ChangeClicked(object sender, EventArgs args)
        {
            Snapshot before = view;
            RefreshState();
            if (!view.CanChange || before.Active != view.Active || before.LegacyVersion != view.LegacyVersion) return;
            bool enable = view.Legacy || !view.Active;
            Snapshot intent = view;
            if (enable && intent.Conflict != null)
            {
                DialogResult result = MessageBox.Show(this,
                    "检测到另一个可能修改弹刀的脚本\n" + intent.Conflict +
                    "\n\n建议先停用其他弹刀脚本，以免重复触发或导致游戏报错。\n仍要启用瞬刃吗？",
                    Title, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2);
                if (result != DialogResult.Yes) return;
            }
            try { setup.Change(intent.Root,enable,intent.Conflict); }
            catch (Exception e) { MessageBox.Show(this,e.Message,Title,MessageBoxButtons.OK,MessageBoxIcon.Warning); }
            RefreshState();
        }
        void ShowDetails(object sender, EventArgs args)
        {
            RefreshState();
            string msg = "游戏目录\n" + folder + "\n\n";
            if (view.Issue != null) msg += view.Issue + "\n\n";
            if (view.Conflict != null) msg += "可能与 " + view.Conflict + " 冲突，建议仅启用一个弹刀脚本。\n\n";
            Report r = view.Last;
            if (r != null)
            {
                msg += "最近的诊断记录    " + r.VersionLabel + "    " + (r.Recorded == DateTime.MinValue ? "" : r.Recorded.ToString("yyyy-MM-dd HH:mm:ss")) + "\n" + r.Summary + "\n";
                if (r.ProjectileSummary != "") msg += r.ProjectileSummary + "\n";
                if (r.SaddlerSummary != "") msg += r.SaddlerSummary + "\n";
                if (r.ProjectileSummary != "" || r.SaddlerSummary != "")
                    msg += "同一次攻击可能产生多次信号。\n";
                if (r.HasBossStats && r.Saddler.HasValue)
                    msg += "萨德勒补判    " + (r.Saddler.Value ? "已开启" : "已关闭") + "\n";
                if (r.KnifeSummary!="") msg += r.KnifeSummary + (r.Krauser==true ? "    补判开启" : "    补判关闭") + "\n";
                if ((r.Version=="1.3" || r.Version=="1.3.1") && r.Ambiguous>=0 && r.Late>=0 && r.Upgrades>=0)
                    msg += "远程补偿 " + r.Upgrades + "    归属不明 " + r.Ambiguous + "    延迟响应 " + r.Late + "\n";
                msg += r.Detail + "\n";
                if (r.State == "ready" && (!r.Perfect.HasValue || r.Perfect < 0))
                    msg += "招架响应指请求后游戏返回的肯定结果，可能含手动操作，不能用来计算完美率。\n";
                if (r.Timing != "") msg += "最近模式    " + r.Timing + "\n";
                msg += "诊断文件位于 reframework\\data\\EdgeParry_status.json\n\n";
            }
            msg += "启用后可关闭此窗口，再从 Steam 启动游戏。单机游玩时请配备可用的小刀。能否完美弹刀由游戏判定。\n\n" +
                "F8  只切换本次游戏的自动弹刀开关。\nInsert  在 Script Generated UI 中打开 Edge Parry。\n" +
                "默认勾选 Perfect timing only，取消勾选后近战和远程都允许普通格挡。\n" +
                "Projectiles: allow regular timing 默认允许飞斧、飞镰和弩箭等使用普通格挡。\n" +
                "Saddler: knife prompt assist 默认开启。仅在里昂本篇巨型萨德勒战中，对可用小刀格挡的攻击补判，允许普通格挡，不自动闪避。\n" +
                "Krauser: knife combo assist 默认开启，按人形克劳萨的招架窗口逐刀判断。\n只尝试完美弹刀时，勾选 Perfect timing only 并关闭三个补判选项。\n\n" +
                "升级会在 reframework 中按原版本备份脚本，如 EdgeParry-v1.2.lua.bak。\n" +
                "启用会在 reframework\\autorun 中放入 EdgeParry.lua。\n停用会将其移至 reframework\\EdgeParry.lua.off。";
            MessageBox.Show(this,msg,Title,MessageBoxButtons.OK,MessageBoxIcon.Information);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            if (view == null) return;
            Graphics g = e.Graphics;
            g.ScaleTransform(scale,scale);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            Art.Mark(g,27,19,39);
            Art.Text(g,"瞬刃",79,13,68,49,27,Art.Main,true);
            Art.Text(g,"RE4 自动弹刀   1.3.1",158,19,220,40,16,Art.Muted,true);
            using (var line = new Pen(Art.Border))
            {
                g.DrawLine(line,145,26,145,51);
                g.DrawLine(line,28,75,616,75);
                g.DrawLine(line,28,306,616,306);
                g.DrawLine(line,206,263,206,284);
            }
            Color dot = view.Running ? Art.Warn : (view.HasFramework && view.Issue == null ? Art.Ok : Art.Warn);
            string status = view.Running ? "游戏运行中" : view.Issue == null ? "框架就绪" : "需要检查";
            Art.Round(g,508,24,107,28,14,Color.FromArgb(40,dot),Color.Transparent);
            using (var brush = new SolidBrush(dot)) g.FillEllipse(brush,521,35,6,6);
            Art.Text(g,status,530,24,77,28,13,dot,true,true);
            string first = view.Active ? "自动弹刀已启用" : view.Dormant ? "自动弹刀已停用" : "自动弹刀未启用";
            string second = view.Active ? "可以关闭此窗口。下次启动游戏时将自动开启。" : "启用后，从 Steam 正常启动游戏即可。";
            if (view.Legacy)
            {
                first = view.LegacyVersion + (view.Active ? " 已启用，可升级" : " 已停用，可升级");
                second = "升级会备份旧脚本，保留已保存的招架设置。";
            }
            if (view.Conflict != null) second = "可能有冲突，请检查 " + view.Conflict;
            if (view.Running) second = "请先退出游戏，再更改脚本。游戏内可按 F8 临时切换。";
            if (view.Running && view.Active && !view.Legacy && view.Last != null && view.Last.OldRecord)
            {
                first = "1.3.1 已安装，等待加载";
                second = "最近运行的是 " + view.Last.Version + "。重启游戏，或在标题界面重载脚本。";
            }
            if (view.Issue != null) { first = "暂时无法更改"; second = view.Issue; }
            Art.Text(g,first,28,86,423,39,23,Art.Main,true);
            Art.Text(g,second,29,125,427,26,13,view.Conflict != null || view.Issue != null ? Art.Warn : Art.Muted);
            Art.Text(g,"游戏目录",29,166,160,27,13,Art.Muted,true);
            Art.Round(g,29,199,476,37,6,Color.FromArgb(15,17,20),Art.Border);
            Art.Text(g,folder,40,199,455,37,12,Art.Main,false,false,true);
            Art.Round(g,29,260,40,27,5,Art.Button,Art.Border);
            Art.Text(g,"F8",29,260,40,27,13,Art.Main,true,true);
            Art.Text(g,"本次游戏内开关",81,258,121,30,13,Art.Muted);
            Art.Round(g,228,260,64,27,5,Art.Button,Art.Border);
            Art.Text(g,"Insert",228,260,64,27,13,Art.Main,true,true);
            Art.Text(g,"Script Generated UI   ›   Edge Parry",306,258,308,30,13,Art.Muted);
            Report r = view.Last;
            string date = (r == null || r.Recorded == DateTime.MinValue) ? "" : "    " + r.Recorded.ToString("MM-dd  HH:mm");
            string label = (r != null && r.VersionLabel != "") ? "    " + r.VersionLabel : "";
            Art.Text(g,"最近记录" + label + date,29,317,470,25,13,Art.Muted,true);
            Art.Text(g,r == null ? "暂无记录，脚本运行后可在这里查看。" : r.Summary,
                     29,343,470,25,14,r == null ? Art.Muted : r.State == "ready" ? Art.Main : Art.Warn);
            if (r != null)
            {
                int y = 369;
                if (r.ProjectileSummary != "")
                {
                    Art.Text(g,r.ProjectileSummary,29,y,470,25,13,Art.Ok);
                    y += 25;
                }
                if (r.SaddlerSummary != "")
                    Art.Text(g,r.SaddlerSummary,29,y,470,25,13,Art.Ok);
                else if (r.OldRecord && !view.Legacy && view.Active)
                    Art.Text(g,"启动游戏并加载 1.3.1 后会更新记录。",29,y,470,25,13,Art.Muted);
            }
        }
    }

    internal static class Program
    {
        [DllImport("user32.dll")] internal static extern bool SetProcessDPIAware();
        [STAThread] static void Main()
        {
            SetProcessDPIAware();
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try { using (var window = new PanelWindow(Setup.DefaultGame,0)) Application.Run(window); }
            catch (Exception ex) { MessageBox.Show(ex.Message,"瞬刃 · RE4 自动弹刀",MessageBoxButtons.OK,MessageBoxIcon.Error); }
        }
    }
}
