# audio_sessions.ps1 - list Core Audio sessions and the process behind each one.
#
# audio_peak.ps1 answers "is anything audible"; this answers "did the game's
# audio engine ever attach to an endpoint". No session means no audio client;
# a muted or idle engine has an Inactive session with peak 0.
#
# Usage:
#   powershell -File audio_sessions.ps1
#   powershell -File audio_sessions.ps1 -ProcessId 2272

param([int]$ProcessId = 0)

$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
public class MMDeviceEnumeratorComObject { }

[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMDeviceEnumerator {
    int EnumAudioEndpoints(int dataFlow, int stateMask, out IMMDeviceCollection devices);
    int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
    int GetDevice(string id, out IMMDevice device);
    int RegisterEndpointNotificationCallback(IntPtr client);
    int UnregisterEndpointNotificationCallback(IntPtr client);
}

[ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMDeviceCollection {
    int GetCount(out uint count);
    int Item(uint index, out IMMDevice device);
}

[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IMMDevice {
    int Activate(ref Guid iid, uint clsCtx, IntPtr activationParams,
                 [MarshalAs(UnmanagedType.IUnknown)] out object iface);
    int OpenPropertyStore(int access, out IntPtr props);
    int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    int GetState(out int state);
}

[ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IAudioSessionManager2 {
    int GetAudioSessionControl(IntPtr guid, uint flags, out IntPtr session);
    int GetSimpleAudioVolume(IntPtr guid, uint flags, out IntPtr vol);
    int GetSessionEnumerator(out IAudioSessionEnumerator e);
    int RegisterSessionNotification(IntPtr n);
    int UnregisterSessionNotification(IntPtr n);
    int RegisterDuckNotification(string id, IntPtr n);
    int UnregisterDuckNotification(IntPtr n);
}

[ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IAudioSessionEnumerator {
    int GetCount(out int count);
    int GetSession(int index, out IAudioSessionControl ctl);
}

[ComImport, Guid("F4B1A599-7266-4319-A8CA-E70ACB11E8CD"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IAudioSessionControl {
    int GetState(out int state);
    int GetDisplayName([MarshalAs(UnmanagedType.LPWStr)] out string name);
    int SetDisplayName(string name, IntPtr guid);
    int GetIconPath([MarshalAs(UnmanagedType.LPWStr)] out string path);
    int SetIconPath(string path, IntPtr guid);
    int GetGroupingParam(out Guid g);
    int SetGroupingParam(ref Guid g, IntPtr ctx);
    int RegisterAudioSessionNotification(IntPtr n);
    int UnregisterAudioSessionNotification(IntPtr n);
}

[ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IAudioSessionControl2 {
    int GetState(out int state);
    int GetDisplayName([MarshalAs(UnmanagedType.LPWStr)] out string name);
    int SetDisplayName(string name, IntPtr guid);
    int GetIconPath([MarshalAs(UnmanagedType.LPWStr)] out string path);
    int SetIconPath(string path, IntPtr guid);
    int GetGroupingParam(out Guid g);
    int SetGroupingParam(ref Guid g, IntPtr ctx);
    int RegisterAudioSessionNotification(IntPtr n);
    int UnregisterAudioSessionNotification(IntPtr n);
    int GetSessionIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string id);
    int GetSessionInstanceIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string id);
    int GetProcessId(out uint pid);
    int IsSystemSoundsSession();
}

public static class AudioSessions {
    public static List<string> Run(int onlyPid) {
        var rows = new List<string>();
        var en = (IMMDeviceEnumerator)new MMDeviceEnumeratorComObject();
        IMMDeviceCollection coll;
        int hr = en.EnumAudioEndpoints(0, 1, out coll);
        if (hr != 0) { rows.Add("EnumAudioEndpoints hr=0x" + hr.ToString("X8")); return rows; }
        uint n; coll.GetCount(out n);
        for (uint i = 0; i < n; i++) {
            IMMDevice dev; coll.Item(i, out dev);
            string devId; dev.GetId(out devId);
            var iid = typeof(IAudioSessionManager2).GUID;
            object o;
            hr = dev.Activate(ref iid, 1, IntPtr.Zero, out o);
            if (hr != 0) { rows.Add(devId + "  activate hr=0x" + hr.ToString("X8")); continue; }
            IAudioSessionManager2 mgr = (IAudioSessionManager2)o;
            IAudioSessionEnumerator se;
            hr = mgr.GetSessionEnumerator(out se);
            if (hr != 0) { rows.Add(devId + "  GetSessionEnumerator hr=0x" + hr.ToString("X8")); continue; }
            int cnt; se.GetCount(out cnt);
            for (int k = 0; k < cnt; k++) {
                IAudioSessionControl ctl;
                if (se.GetSession(k, out ctl) != 0) continue;
                IAudioSessionControl2 c2 = (IAudioSessionControl2)ctl;
                uint pid; string sname = "";
                c2.GetProcessId(out pid);
                try { c2.GetSessionIdentifier(out sname); } catch { }
                if (onlyPid != 0 && pid != onlyPid) continue;
                int st; c2.GetState(out st);
                string state = st == 0 ? "Inactive" : (st == 1 ? "Active" : (st == 2 ? "Expired" : "?" + st));
                rows.Add(string.Format("{0}  pid={1} state={2}  id={3}", devId, pid, state, sname));
            }
        }
        return rows;
    }
}
'@

$rows = [AudioSessions]::Run($ProcessId)
"devices/sessions: $($rows.Count)"
$rows | ForEach-Object { $_ }

if ($ProcessId -ne 0) {
    $hit = $rows | Where-Object { $_ -match "pid=$ProcessId\b" }
    ""
    if ($hit) { "VERDICT: pid $ProcessId HAS an audio session" } else { "VERDICT: pid $ProcessId has NO audio session on any render endpoint" }
}
