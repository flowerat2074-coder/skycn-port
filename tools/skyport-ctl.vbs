' skyport-ctl.vbs —— 通过 WScript.Shell 操作启动器窗口，避免依赖 macOS 辅助功能权限
' 用法: wine cscript //nologo skyport-ctl.vbs <launcher-pid> [max|restore|keys]
Option Explicit

Dim sh, pid, mode, ok, i
Set sh = CreateObject("WScript.Shell")

If WScript.Arguments.Count < 1 Then
    WScript.Echo "usage: skyport-ctl.vbs <pid> [max|restore|keys]"
    WScript.Quit 2
End If

pid = WScript.Arguments(0)
mode = "max"
If WScript.Arguments.Count >= 2 Then mode = LCase(WScript.Arguments(1))

ok = False
For i = 1 To 20
    If sh.AppActivate(CLng(pid)) Then
        ok = True
        Exit For
    End If
    WScript.Sleep 300
Next

If Not ok Then
    WScript.Echo "activate failed"
    WScript.Quit 1
End If

WScript.Sleep 400

If mode = "max" Then
    sh.SendKeys "% x"
ElseIf mode = "restore" Then
    sh.SendKeys "% r"
End If

WScript.Sleep 600
WScript.Echo "done mode=" & mode
