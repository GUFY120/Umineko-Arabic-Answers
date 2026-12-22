using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Drawing;
using System.Windows.Forms;
using System.Threading;

namespace UminekoArabicLauncher {
    public static class Entry {
        public static void Run(string packageRoot, bool testOnly) {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            using (var form = new Launcher(packageRoot)) {
                if (testOnly) { form.SelfTest(); return; }
                Application.Run(form);
            }
        }
    }
    internal sealed class Launcher : Form {
        private readonly Color bg=Color.FromArgb(21,19,29), card=Color.FromArgb(34,30,44), field=Color.FromArgb(25,23,34), gold=Color.FromArgb(226,183,107), muted=Color.FromArgb(180,174,194), white=Color.FromArgb(247,240,247), green=Color.FromArgb(124,215,168), red=Color.FromArgb(247,148,154);
        private readonly string package, engine;
        private TextBox location, log;
        private Label feedback, stage;
        private Button browse, check, install, restore, play, copy;
        private ProgressBar progress;
        private bool busy;
        private Process worker;
        private string activeJob="", lastResult="", verifiedPath="";
        private bool sawSuccess, sawAlready, sawRestore, sawNoRestore, sawCheck;
        private readonly StringBuilder completeLog = new StringBuilder();

        internal Launcher(string folder) {
            package=Path.GetFullPath(folder);
            engine=Path.Combine(package,"Install-Answers.ps1");
            Text="Umineko | تعريب أرك الأجوبة"; StartPosition=FormStartPosition.CenterScreen;
            ClientSize=new Size(870,680); MinimumSize=new Size(780,640);
            AutoScaleMode=AutoScaleMode.Dpi;
            Font=new Font("Segoe UI",10f); BackColor=bg; ForeColor=white;
            var layout=new TableLayoutPanel { Dock=DockStyle.Fill, Padding=new Padding(20), ColumnCount=1, RowCount=7, BackColor=bg };
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,108));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,112));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,57));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,48));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,38));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,42));
            Controls.Add(layout);
            var header=new Panel { Dock=DockStyle.Fill, BackColor=card, Margin=new Padding(0,0,0,12) };
            var brand=new Label { Text="UMINEKO / ANSWERS", Font=new Font("Segoe UI",11f,FontStyle.Bold), ForeColor=gold, AutoSize=true, Location=new Point(18,16) };
            var ep=new Label { Text="EP 5   ·   EP 6   ·   EP 7   ·   EP 8", Font=new Font("Segoe UI",10f), ForeColor=muted, AutoSize=true, Location=new Point(18,49) };
            var title=new Label { Dock=DockStyle.Right, Width=420, Text="تعريب أرك الأجوبة", Font=new Font("Segoe UI",25f,FontStyle.Bold), TextAlign=ContentAlignment.MiddleLeft, Padding=new Padding(0,0,20,0), ForeColor=white, RightToLeft=RightToLeft.Yes };
            header.Controls.Add(title); header.Controls.Add(brand); header.Controls.Add(ep); layout.Controls.Add(header,0,0);

            var choose=new TableLayoutPanel { Dock=DockStyle.Fill, BackColor=card, ColumnCount=2, RowCount=3, Padding=new Padding(12,8,12,7), Margin=new Padding(0,0,0,10) };
            choose.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,134)); choose.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            choose.RowStyles.Add(new RowStyle(SizeType.Absolute,26)); choose.RowStyles.Add(new RowStyle(SizeType.Absolute,34)); choose.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            var pathLabel=RtLabel("مجلد اللعبة",white,true); choose.Controls.Add(pathLabel,0,0); choose.SetColumnSpan(pathLabel,2);
            browse=MakeButton("استعراض…",gold,field); browse.Margin=new Padding(0,0,8,0); browse.Click+=delegate{ Browse(); };
            location=new TextBox { Dock=DockStyle.Fill, BackColor=field, ForeColor=white, BorderStyle=BorderStyle.FixedSingle, Font=new Font("Segoe UI",11f), RightToLeft=RightToLeft.No, Margin=new Padding(0,3,0,0) };
            location.TextChanged+=delegate{ if(!busy){verifiedPath="";SetReady();} };
            choose.Controls.Add(browse,0,1);choose.Controls.Add(location,1,1);
            var pathHint=RtLabel("اختر المجلد الذي يحتوي على onscripter-ru.exe و en.file، وأغلق اللعبة قبل التثبيت.",muted,false);
            choose.Controls.Add(pathHint,0,2);choose.SetColumnSpan(pathHint,2);
            layout.Controls.Add(choose,0,1);

            var actions=new TableLayoutPanel { Dock=DockStyle.Fill, ColumnCount=4, RowCount=1, Margin=new Padding(0,0,0,8) };
            actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,21));actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,25));actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,25));actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,29));
            play=MakeButton("تشغيل اللعبة",white,card); restore=MakeButton("إزالة تعريب الأجوبة",white,card); check=MakeButton("فحص التوافق",white,card); install=MakeButton("تثبيت التعريب",field,gold);
            play.Click+=delegate{LaunchGame();}; restore.Click+=delegate{BeginJob("restore");};check.Click+=delegate{BeginJob("check");};install.Click+=delegate{BeginJob("install");};
            actions.Controls.Add(play,0,0);actions.Controls.Add(restore,1,0);actions.Controls.Add(check,2,0);actions.Controls.Add(install,3,0);layout.Controls.Add(actions,0,2);

            feedback=RtLabel("",muted,true);feedback.BackColor=card;feedback.Padding=new Padding(12,0,12,0);feedback.Margin=new Padding(0,0,0,8);layout.Controls.Add(feedback,0,3);
            var prog=new TableLayoutPanel { Dock=DockStyle.Fill, ColumnCount=2, RowCount=1, Margin=new Padding(0,0,0,8) };
            prog.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,55)); prog.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,45));
            progress=new ProgressBar{Dock=DockStyle.Fill,Style=ProgressBarStyle.Continuous,Minimum=0,Maximum=100,Margin=new Padding(0,7,8,7)};
            stage=RtLabel("جاهز",muted,false); prog.Controls.Add(progress,0,0);prog.Controls.Add(stage,1,0);layout.Controls.Add(prog,0,4);

            var logs=new TableLayoutPanel { Dock=DockStyle.Fill, ColumnCount=1, RowCount=2, BackColor=card, Padding=new Padding(12,4,12,10), Margin=new Padding(0,0,0,8) };
            logs.RowStyles.Add(new RowStyle(SizeType.Absolute,30)); logs.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            logs.Controls.Add(RtLabel("سجل المثبّت",muted,true),0,0);
            log=new TextBox { Multiline=true, ReadOnly=true, Dock=DockStyle.Fill, BackColor=field, ForeColor=white, BorderStyle=BorderStyle.FixedSingle, ScrollBars=ScrollBars.Vertical, WordWrap=true, Font=new Font("Consolas",10f), RightToLeft=RightToLeft.No };
            logs.Controls.Add(log,0,1);layout.Controls.Add(logs,0,5);

            var footer=new TableLayoutPanel { Dock=DockStyle.Fill, ColumnCount=4, RowCount=1 };
            footer.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,119));footer.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,125));footer.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,115));footer.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            copy=MakeButton("نسخ السجل",white,card); copy.Click+=delegate{ try{if(completeLog.Length>0)Clipboard.SetText(completeLog.ToString());}catch(Exception ex){Warn(ex.Message);} };
            var node=MakeButton("تنزيل Node.js",white,card);node.Click+=delegate{OpenUrl("https://nodejs.org/");};
            var github=MakeButton("GitHub",white,card);github.Click+=delegate{OpenUrl("https://github.com/GUFY120/Umineko-Arabic-Answers");};
            footer.Controls.Add(copy,0,0);footer.Controls.Add(node,1,0);footer.Controls.Add(github,2,0);
            footer.Controls.Add(RtLabel("الحلقات 5–8 فقط · لا يحذف محفوظاتك",muted,false),3,0);layout.Controls.Add(footer,0,6);
            FormClosing+=delegate(object sender,FormClosingEventArgs e){if(busy){e.Cancel=true;Warn("انتظر حتى ينتهي المثبّت قبل إغلاق النافذة.");}};
            var auto=FindGameFolder(package); if(auto!=null)location.Text=auto;SetReady();
        }
        private Label RtLabel(string text,Color color,bool bold) { return new Label { Text=text, Dock=DockStyle.Fill, ForeColor=color, RightToLeft=RightToLeft.Yes, TextAlign=ContentAlignment.MiddleLeft, Font=new Font("Segoe UI",10f,bold?FontStyle.Bold:FontStyle.Regular), AutoEllipsis=true }; }
        private Button MakeButton(string text,Color fg,Color back) {
            var b=new Button{Text=text,Dock=DockStyle.Fill,BackColor=back,ForeColor=fg,FlatStyle=FlatStyle.Flat,Font=new Font("Segoe UI",10f,FontStyle.Bold),Cursor=Cursors.Hand,Margin=new Padding(3,2,3,2),UseVisualStyleBackColor=false};
            b.FlatAppearance.BorderSize=0;b.FlatAppearance.MouseOverBackColor=Color.FromArgb(Math.Min(255,back.R+15),Math.Min(255,back.G+15),Math.Min(255,back.B+15)); return b;
        }
        private static bool ValidGame(string p) {
            try {return !String.IsNullOrWhiteSpace(p)&&Directory.Exists(p)&&File.Exists(Path.Combine(p,"onscripter-ru.exe"))&&File.Exists(Path.Combine(p,"en.file"));}catch{return false;}
        }
        private static string FindGameFolder(string start) {
            try {var d=new DirectoryInfo(start);for(int i=0;i<7&&d!=null;i++,d=d.Parent)if(ValidGame(d.FullName))return d.FullName;}catch{}return null;
        }
        private string SelectedFolder() {return Path.GetFullPath(location.Text.Trim().Trim('"'));}
        private void SetReady() {
            bool valid=ValidGame(location.Text.Trim().Trim('"'));
            browse.Enabled=location.Enabled=!busy;check.Enabled=install.Enabled=restore.Enabled=play.Enabled=valid&&!busy&&File.Exists(engine);
            if(busy)return;
            feedback.ForeColor=valid?green:muted;
            if(!File.Exists(engine)){feedback.ForeColor=red;feedback.Text="ملفات المثبّت ناقصة؛ فك ضغط المشروع بالكامل.";}
            else feedback.Text=valid?"تم العثور على ملفات اللعبة. افحص التوافق قبل التثبيت.":"حدد مجلد لعبة ONScripter-RU للبدء.";
        }
        private void Browse() {
            using(var d=new FolderBrowserDialog{Description="اختر مجلد لعبة أومينيكو",ShowNewFolderButton=false}) {
                if(Directory.Exists(location.Text))d.SelectedPath=location.Text;else if(Directory.Exists(package))d.SelectedPath=package;
                if(d.ShowDialog(this)==DialogResult.OK)location.Text=d.SelectedPath;
            }
        }
        private void Warn(string msg) {MessageBox.Show(this,msg,"أومينيكو",MessageBoxButtons.OK,MessageBoxIcon.Information,MessageBoxDefaultButton.Button1,MessageBoxOptions.RtlReading|MessageBoxOptions.RightAlign);}
        private bool Confirm(string msg) {return MessageBox.Show(this,msg,"تأكيد العملية",MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2,MessageBoxOptions.RtlReading|MessageBoxOptions.RightAlign)==DialogResult.Yes;}
        private static string Literal(string s) {return "'"+s.Replace("'","''")+"'";}
        private static string BuildPayload(string installer,string folder,string job) {
            return "$ProgressPreference='SilentlyContinue'; [Console]::OutputEncoding = [System.Text.Encoding]::UTF8; $OutputEncoding=[Console]::OutputEncoding; & "+Literal(installer)+" -GameDirectory "+Literal(folder)+" -Action "+(job=="restore"?"Remove":"Install")+(job=="check"?" -CheckOnly":"")+"; exit $LASTEXITCODE";
        }
        private void BeginJob(string job) {
            if(busy||!ValidGame(location.Text.Trim().Trim('"')))return;
            if(job=="install"&&!Confirm("سيجري تثبيت تعريب الحلقات 5–8 فقط، مع التحقق من بقاء حوارات الحلقات 1–4 دون تغيير. هل تريد المتابعة؟"))return;
            if(job=="restore"&&!Confirm("هل تريد إزالة تعريب أرك الأجوبة (الحلقات 5–8) فقط؟ سيبقى تعريب أرك الأسئلة الذي كان لديك قبل التثبيت، ولن تُحذف ملفات الحفظ."))return;
            string target=SelectedFolder();
            StartJob(job,target);
        }
        private void StartJob(string job,string target) {
            busy=true; activeJob=job; sawSuccess=sawAlready=sawRestore=sawNoRestore=sawCheck=false;lastResult="";completeLog.Clear();log.Clear();
            SetReady(); feedback.Text="العملية جارية، لا تغلق النافذة أو تشغّل اللعبة.";feedback.ForeColor=gold;stage.Text=job=="restore"?"إزالة تعريب أرك الأجوبة…":job=="check"?"فحص التوافق…":"بدء فحص التوافق…";
            progress.Style=ProgressBarStyle.Marquee;progress.MarqueeAnimationSpeed=35;
            try {
                var ps=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"System32","WindowsPowerShell","v1.0","powershell.exe");
                string encoded=Convert.ToBase64String(Encoding.Unicode.GetBytes(BuildPayload(engine,target,job)));
                worker=new Process{StartInfo=new ProcessStartInfo{FileName=ps,Arguments="-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand "+encoded,WorkingDirectory=package,UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true,StandardOutputEncoding=Encoding.UTF8,StandardErrorEncoding=Encoding.UTF8}};
                var p=worker;
                p.OutputDataReceived+=delegate(object s,DataReceivedEventArgs e){PostLine(e.Data);};
                p.ErrorDataReceived+=delegate(object s,DataReceivedEventArgs e){PostLine(e.Data);};
                if(!p.Start())throw new InvalidOperationException("تعذر بدء المثبّت.");
                p.BeginOutputReadLine();p.BeginErrorReadLine();
                ThreadPool.QueueUserWorkItem(delegate{int exit=1;try{p.WaitForExit();exit=p.ExitCode;}catch{}finally{p.Dispose();}if(!IsDisposed)try{BeginInvoke((Action)delegate{FinishJob(exit,job,target);});}catch(InvalidOperationException){}});
            }catch(Exception ex){AppendLine(ex.Message);if(worker!=null)worker.Dispose();FinishJob(1,job,target);}
        }
        private void PostLine(string line) {if(line==null||IsDisposed)return;try{BeginInvoke((Action)delegate{AppendLine(line);});}catch(InvalidOperationException){}}
        private void AppendLine(string line) {
            if(line.StartsWith("#< CLIXML")||line.StartsWith("<Objs Version="))return;
            completeLog.AppendLine(line);log.AppendText(line+Environment.NewLine);
            if(line.StartsWith("Checking script structure"))stage.Text="فحص بنية السكربت وملفات اللعبة…";
            if(line.StartsWith("Extracting the compatible"))stage.Text="استخراج سكربت أرك الأسئلة…";
            if(line.StartsWith("Rendering localized artwork"))stage.Text="إعادة رسم الصور والشارات…";
            if(line.StartsWith("Artwork batch "))stage.Text="معالجة الصور: "+line.Substring("Artwork batch ".Length);
            if(line.StartsWith("Reusing the verified artwork"))stage.Text="استخدام الصور التي تم التحقق منها…";
            if(line.StartsWith("Building and verifying"))stage.Text="بناء الحلقات الأربع والتحقق منها…";
            if(line.StartsWith("SUCCESS: Episodes 5-8 installed."))sawSuccess=true;
            if(line.StartsWith("This version is already installed and verified."))sawAlready=true;
            if(line.StartsWith("SUCCESS: Answers Arc removed.")||line.StartsWith("Questions Arc restored."))sawRestore=true;
            if(line.StartsWith("No recognized Answers Arc installation"))sawNoRestore=true;
            if(line.StartsWith("Compatibility check passed."))sawCheck=true;
            if(line.StartsWith("INSTALLATION STOPPED:"))lastResult=line.Substring("INSTALLATION STOPPED:".Length).Trim();
        }
        private static string Failure(string reason) {
            if(reason.StartsWith("Close Umineko"))return "أغلق اللعبة تماماً ثم أعد المحاولة.";
            if(reason.Contains("Node.js"))return "ثبّت Node.js الإصدار 18 أو أحدث ثم افتح اللانشر من جديد.";
            if(reason.Contains("Unsupported script")||reason.Contains("incompatible")||reason.Contains("Incompatible")||reason.Contains("Different reference image"))return "هذه النسخة غير متوافقة. راجع تفاصيل السجل.";
            if(reason.Contains("Missing required file"))return "ملفات اللعبة المطلوبة ناقصة. راجع سجل المثبّت.";
            if(reason.Contains("Arabic Typesetting"))return "خط Arabic Typesetting المطلوب غير موجود.";
            if(reason.Contains("free disk space"))return "تحتاج إلى مساحة حرة لا تقل عن 1 غيغابايت.";
            if(reason.Contains("backup"))return "تعذر العثور على النسخة الأصلية المطابقة. راجع السجل.";
            return "توقفت العملية. راجع سجل المثبّت لمعرفة السبب.";
        }
        private void FinishJob(int code,string job,string target) {
            busy=false;worker=null;progress.MarqueeAnimationSpeed=0;progress.Style=ProgressBarStyle.Continuous;SetReady();
            bool ok=code==0&&(job=="check"?sawCheck:job=="install"?(sawSuccess||sawAlready):(sawRestore||sawNoRestore));
            progress.Value=ok?100:0;stage.Text=ok?"انتهت العملية":"توقفت العملية";feedback.ForeColor=ok?green:red;
            if(!ok){feedback.Text=Failure(lastResult);return;}
            if(job=="check"){verifiedPath=target;feedback.Text="فحص التوافق ناجح. لم تتغير ملفات اللعبة.";}
            else if(job=="install"){feedback.Text=sawAlready?"هذه النسخة مثبتة بالفعل وتم التحقق منها.":"اكتمل تثبيت الحلقات 5–8 بنجاح. يمكنك تشغيل اللعبة.";verifiedPath=target;}
            else{feedback.Text=sawRestore?"تمت إزالة تعريب الأجوبة فقط. بقي تعريب الأسئلة محفوظاً.":"تعريب الأجوبة غير مثبّت أو غير معروف؛ لم تتغير الملفات.";verifiedPath="";}
        }
        private void LaunchGame() {
            if(busy||!ValidGame(location.Text.Trim().Trim('"')))return;
            try{var root=SelectedFolder();Process.Start(new ProcessStartInfo{FileName=Path.Combine(root,"onscripter-ru.exe"),WorkingDirectory=root,UseShellExecute=true});}catch(Exception ex){Warn(ex.Message);}
        }
        private void OpenUrl(string link) {try{Process.Start(new ProcessStartInfo{FileName=link,UseShellExecute=true});}catch(Exception ex){Warn(ex.Message);}}
        internal void SelfTest() {
            if(!File.Exists(engine))throw new Exception("Installer missing");
            if(!BuildPayload(@"C:\Test's\Install.ps1",@"C:\Game's Folder","check").Contains("'C:\\Game''s Folder' -Action Install -CheckOnly"))throw new Exception("Unsafe payload escaping");
            if(!BuildPayload(engine,package,"restore").EndsWith("-Action Remove; exit $LASTEXITCODE"))throw new Exception("Restore arguments");
            if(!BuildPayload(engine,package,"install").EndsWith("-Action Install; exit $LASTEXITCODE"))throw new Exception("Install arguments");
            if(ValidGame(package))throw new Exception("Installer folder incorrectly detected as game");
            var detected=FindGameFolder(package);
            if(detected!=null&&!ValidGame(detected))throw new Exception("Detection invalid");
            CreateControl(); PerformLayout();
            AppendLine("Compatibility check passed. No game files changed.");FinishJob(0,"check",package);
            if(!feedback.Text.Contains("ناجح"))throw new Exception("Check status");
            AppendLine("SUCCESS: Episodes 5-8 installed. Questions Arc and save files retained.");FinishJob(0,"install",package);
            if(!feedback.Text.Contains("بنجاح"))throw new Exception("Install status");
            AppendLine("SUCCESS: Answers Arc removed. Original pre-install script verified; save files and all original assets are unchanged.");FinishJob(0,"restore",package);
            if(!feedback.Text.Contains("إزالة"))throw new Exception("Restore status");
            AppendLine("INSTALLATION STOPPED: Node.js 18 or later is required.");FinishJob(1,"install",package);
            if(!feedback.Text.Contains("Node.js"))throw new Exception("Failure status");
            Console.WriteLine("PASS: UI layout, detection, command quoting, success, restore, failure.");
        }
    }
}