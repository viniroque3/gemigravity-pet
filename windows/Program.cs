using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net;
using System.Speech.Recognition;
using System.Text;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace GemiGravityPet;

internal static class Program
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new PetForm());
    }
}

public sealed class PetForm : Form
{
    private readonly WebView2 _webView = new();
    private readonly NotifyIcon _tray = new();
    private readonly HttpListener _http = new();
    private readonly ConcurrentDictionary<string, TaskCompletionSource<string>> _approvals = new();
    private SpeechRecognitionEngine? _recognizer;
    private bool _dnd;
    private bool _approvalsEnabled = true;
    private readonly string _userName;
    private readonly string _topicsPath;

    public PetForm()
    {
        _userName = Environment.UserName;
        _topicsPath = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
            ".gemini", "config", "gemigravity_recent_topics.json"
        );

        FormBorderStyle = FormBorderStyle.None;
        TopMost = true;
        ShowInTaskbar = false;
        AllowDrop = true;
        BackColor = Color.LimeGreen;
        TransparencyKey = Color.LimeGreen;
        Size = new Size(276, 284);
        StartPosition = FormStartPosition.Manual;

        var area = Screen.PrimaryScreen!.WorkingArea;
        Location = new Point(area.Right - Width - 20, area.Bottom - Height - 20);

        _webView.Dock = DockStyle.Fill;
        _webView.DefaultBackgroundColor = Color.Transparent;
        Controls.Add(_webView);

        DragEnter += (_, e) =>
        {
            if (e.Data?.GetDataPresent(DataFormats.FileDrop) == true)
            {
                e.Effect = DragDropEffects.Copy;
                EvalJS("window.GemiGravity && window.GemiGravity.setDragOver(true);");
            }
        };
        DragLeave += (_, _) => EvalJS("window.GemiGravity && window.GemiGravity.setDragOver(false);");
        DragDrop += (_, e) =>
        {
            EvalJS("window.GemiGravity && window.GemiGravity.setDragOver(false);");
            if (e.Data?.GetData(DataFormats.FileDrop) is string[] files && files.Length > 0)
            {
                SetExpanded(true);
                EvalJS($"window.GemiGravity && window.GemiGravity.addAttachments({JsonSerializer.Serialize(files)});");
            }
        };

        SetupTray();
        Load += async (_, _) =>
        {
            await _webView.EnsureCoreWebView2Async();
            _webView.CoreWebView2.WebMessageReceived += OnWebMessage;
            var html = Path.Combine(AppContext.BaseDirectory, "web", "pet.html");
            _webView.CoreWebView2.Navigate(new Uri(html).AbsoluteUri);
            StartHttpServer();
        };
    }

    private void SetupTray()
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add("GemiGravity Pet").Enabled = false;
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Open Command Bar", null, (_, _) => EvalJS("window.GemiGravity && window.GemiGravity.setCommandBarOpen(true);"));
        menu.Items.Add("Do Not Disturb", null, (s, _) =>
        {
            _dnd = !_dnd;
            if (s is ToolStripMenuItem item) item.Checked = _dnd;
        });
        menu.Items.Add("Pet Approvals", null, (s, _) =>
        {
            _approvalsEnabled = !_approvalsEnabled;
            if (s is ToolStripMenuItem item) item.Checked = _approvalsEnabled;
        });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit", null, (_, _) => Close());

        _tray.Text = "GemiGravity Pet";
        _tray.Icon = SystemIcons.Application;
        _tray.ContextMenuStrip = menu;
        _tray.Visible = true;
    }

    private void SetExpanded(bool expanded)
    {
        var target = expanded ? new Size(324, 400) : new Size(276, 284);
        var oldBottom = Bottom;
        var oldCenterX = Left + Width / 2;
        Size = target;
        Location = new Point(oldCenterX - Width / 2, oldBottom - Height);
        if (expanded) Activate();
    }

    private void EvalJS(string script)
    {
        if (InvokeRequired) { BeginInvoke(() => EvalJS(script)); return; }
        _webView.CoreWebView2?.ExecuteScriptAsync(script);
    }

    private void OnWebMessage(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        using var doc = JsonDocument.Parse(e.WebMessageAsJson);
        var root = doc.RootElement;
        var action = root.TryGetProperty("action", out var a) ? a.GetString() : "";

        switch (action)
        {
            case "openCommandBar":
                SetExpanded(true);
                break;
            case "closeCommandBar":
            case "cancelTopicPicker":
                StopMic();
                SetExpanded(false);
                break;
            case "toggleMic":
                ToggleMic();
                break;
            case "stopMic":
                StopMic();
                break;
            case "submitCommand":
                var txt = root.GetProperty("text").GetString() ?? "";
                var topicsJson = File.Exists(_topicsPath) ? File.ReadAllText(_topicsPath) : "[]";
                SetExpanded(true);
                EvalJS($"window.GemiGravity && window.GemiGravity.showTopicPicker({topicsJson}, {JsonSerializer.Serialize(txt)});");
                break;
            case "executeForTopic":
                var prompt = root.GetProperty("text").GetString() ?? "";
                var topicId = root.TryGetProperty("topicId", out var tid) ? tid.GetString() ?? "" : "";
                var projectId = root.TryGetProperty("projectId", out var pid) ? pid.GetString() ?? "" : "";
                var cwd = root.TryGetProperty("cwd", out var c) ? c.GetString() ?? "" : "";
                var attachments = root.TryGetProperty("attachments", out var att)
                    ? att.EnumerateArray().Select(x => x.GetString() ?? "").Where(x => x.Length > 0).ToList()
                    : new List<string>();
                Task.Run(() => RunAgy(prompt, topicId, projectId, cwd, attachments));
                break;
            case "approvalDecision":
                var reqId = root.TryGetProperty("requestId", out var rid) ? rid.GetString() ?? "" : "";
                var dec = root.TryGetProperty("decision", out var d) ? d.GetString() ?? "ask" : "ask";
                if (_approvals.TryRemove(reqId, out var tcs)) tcs.TrySetResult(dec);
                SetExpanded(false);
                break;
        }
    }

    private void ToggleMic()
    {
        if (_recognizer != null) { StopMic(); return; }
        try
        {
            _recognizer = new SpeechRecognitionEngine();
            _recognizer.LoadGrammar(new DictationGrammar());
            _recognizer.SetInputToDefaultAudioDevice();
            _recognizer.SpeechRecognized += (_, args) =>
            {
                EvalJS($"window.GemiGravity && window.GemiGravity.setTranscript({JsonSerializer.Serialize(args.Result.Text)}, true);");
                StopMic();
            };
            _recognizer.RecognizeAsync(RecognizeMode.Multiple);
            EvalJS("window.GemiGravity && window.GemiGravity.setMicState(true);");
        }
        catch
        {
            EvalJS("window.GemiGravity && window.GemiGravity.setMicState(false);");
        }
    }

    private void StopMic()
    {
        _recognizer?.RecognizeAsyncCancel();
        _recognizer?.Dispose();
        _recognizer = null;
        EvalJS("window.GemiGravity && window.GemiGravity.setMicState(false);");
    }

    private void RunAgy(string prompt, string topicId, string projectId, string cwd, List<string> attachments)
    {
        EvalJS("window.GemiGravity && window.GemiGravity.setState('thinking', 'Thinking...');");
        var fullPrompt = attachments.Count > 0
            ? $"[Attached files]:\n{string.Join("\n", attachments.Select(a => $"- {a}"))}\n\n{prompt}"
            : prompt;

        var psi = new ProcessStartInfo("agy")
        {
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        psi.ArgumentList.Add("--mode");
        psi.ArgumentList.Add("auto");
        if (!string.IsNullOrEmpty(projectId) && projectId != "outside-of-project")
        {
            psi.ArgumentList.Add("--project");
            psi.ArgumentList.Add(projectId);
        }
        if (!string.IsNullOrEmpty(topicId))
        {
            psi.ArgumentList.Add("--conversation");
            psi.ArgumentList.Add(topicId);
        }
        psi.ArgumentList.Add("-p");
        psi.ArgumentList.Add(fullPrompt);

        try
        {
            using var proc = Process.Start(psi)!;
            var output = proc.StandardOutput.ReadToEnd().Trim();
            proc.WaitForExit();
            if (!string.IsNullOrEmpty(output))
            {
                EvalJS($"window.GemiGravity && window.GemiGravity.setState('happy', {JsonSerializer.Serialize($"{_userName}, finished: {prompt[..Math.Min(48, prompt.Length)]}")});");
                EvalJS($"window.GemiGravity && window.GemiGravity.showReply({JsonSerializer.Serialize(output)});");
                return;
            }
        }
        catch { }
        EvalJS("window.GemiGravity && window.GemiGravity.setState('error', 'Error calling agy');");
    }

    private void StartHttpServer()
    {
        _http.Prefixes.Add("http://127.0.0.1:23334/");
        _http.Start();
        Task.Run(async () =>
        {
            while (_http.IsListening)
            {
                var ctx = await _http.GetContextAsync();
                _ = Task.Run(() => HandleHttp(ctx));
            }
        });
    }

    private async Task HandleHttp(HttpListenerContext ctx)
    {
        string respJson = "{\"ok\":true}";
        if (ctx.Request.HttpMethod == "GET" && ctx.Request.Url?.AbsolutePath == "/health")
        {
            respJson = "{\"status\":\"ok\",\"app\":\"gemigravity-pet\",\"platform\":\"windows\"}";
        }
        else if (ctx.Request.HttpMethod == "POST")
        {
            using var reader = new StreamReader(ctx.Request.InputStream, Encoding.UTF8);
            var body = await reader.ReadToEndAsync();
            using var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(body) ? "{}" : body);
            var root = doc.RootElement;

            if (ctx.Request.Url?.AbsolutePath == "/state" && !_dnd)
            {
                var st = root.TryGetProperty("state", out var s) ? s.GetString() ?? "idle" : "idle";
                var lbl = root.TryGetProperty("label", out var l) ? l.GetString() ?? "" : "";
                EvalJS($"window.GemiGravity && window.GemiGravity.setState({JsonSerializer.Serialize(st)}, {JsonSerializer.Serialize(lbl)});");
            }
            else if (ctx.Request.Url?.AbsolutePath == "/permission")
            {
                if (_dnd || !_approvalsEnabled)
                {
                    respJson = "{\"decision\":\"ask\"}";
                }
                else
                {
                    var reqId = Guid.NewGuid().ToString();
                    var tool = root.TryGetProperty("tool", out var t) ? t.GetString() ?? "tool" : "tool";
                    var detail = root.TryGetProperty("detail", out var d) ? d.GetString() ?? "" : "";
                    var tcs = new TaskCompletionSource<string>();
                    _approvals[reqId] = tcs;
                    BeginInvoke(() => SetExpanded(true));
                    EvalJS($"window.GemiGravity && window.GemiGravity.setState('approval', {JsonSerializer.Serialize($"{_userName}, I need your approval!")});");
                    EvalJS($"window.GemiGravity && window.GemiGravity.showApproval({JsonSerializer.Serialize(reqId)}, {JsonSerializer.Serialize(tool)}, {JsonSerializer.Serialize(detail)}, {JsonSerializer.Serialize(_userName)});");
                    var winner = await Task.WhenAny(tcs.Task, Task.Delay(24000));
                    var decision = winner == tcs.Task ? tcs.Task.Result : "ask";
                    _approvals.TryRemove(reqId, out _);
                    EvalJS("window.GemiGravity && window.GemiGravity.hideApproval();");
                    respJson = $"{{\"decision\":\"{decision}\"}}";
                }
            }
        }

        var bytes = Encoding.UTF8.GetBytes(respJson);
        ctx.Response.ContentType = "application/json";
        ctx.Response.ContentLength64 = bytes.Length;
        await ctx.Response.OutputStream.WriteAsync(bytes);
        ctx.Response.Close();
    }
}
