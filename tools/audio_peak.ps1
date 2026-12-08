param(
    [int]$Seconds = 8,
    [int]$IntervalMs = 400,
    [switch]$Validate
)

# Read every active render endpoint's peak meter with Core Audio.
#
# Why: in the black post-load state pixels cannot tell a cutscene from an idle
# engine, but a moving endpoint peak can. -Validate plays a known WAV first.
#
# Uses only documented COM: MMDeviceEnumerator -> IMMDevice -> IAudioMeterInformation.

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
    int OpenPropertyStore(uint access, out IntPtr properties);
    int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    int GetState(out uint state);
}

[ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IAudioMeterInformation {
    int GetPeakValue(out float peak);
    int GetMeteringChannelCount(out uint count);
    int GetChannelsPeakValues(uint count, [Out] float[] peaks);
    int QueryHardwareSupport(out uint mask);
}

public static class AudioPeak {
    static readonly Guid IID_Meter = new Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064");

    static float MeterOf(IMMDevice dev, out uint channels) {
        channels = 0;
        object o;
        Guid iid = IID_Meter;
        int hr = dev.Activate(ref iid, 23 /*CLSCTX_ALL*/, IntPtr.Zero, out o);
        if (hr != 0) return -1;
        var meter = (IAudioMeterInformation)o;
        float p;
        meter.GetPeakValue(out p);
        meter.GetMeteringChannelCount(out channels);
        Marshal.ReleaseComObject(meter);
        return p;
    }

    // Returns one line per active render endpoint: id, peak, channels.
    public static string[] Peaks() {
        var list = new List<string>();
        var en = (IMMDeviceEnumerator)(new MMDeviceEnumeratorComObject());
        IMMDeviceCollection col;
        int hr = en.EnumAudioEndpoints(0 /*eRender*/, 1 /*ACTIVE*/, out col);
        if (hr != 0) { list.Add("enum hr=0x" + hr.ToString("X8")); return list.ToArray(); }
        uint n; col.GetCount(out n);
        for (uint i = 0; i < n; i++) {
            IMMDevice dev;
            if (col.Item(i, out dev) != 0) continue;
            string id; dev.GetId(out id);
            uint ch; float p = MeterOf(dev, out ch);
            list.Add(id + "|" + p.ToString("F4") + "|" + ch);
            Marshal.ReleaseComObject(dev);
        }
        Marshal.ReleaseComObject(col);
        Marshal.ReleaseComObject(en);
        return list.ToArray();
    }

    public static float MaxPeak() {
        float best = 0f;
        foreach (string s in Peaks()) {
            string[] parts = s.Split('|');
            if (parts.Length == 3) {
                float p;
                if (float.TryParse(parts[1], System.Globalization.NumberStyles.Float,
                                    System.Globalization.CultureInfo.InvariantCulture, out p) && p > best)
                    best = p;
            }
        }
        return best;
    }
}
'@

if ($Validate) {
    "validation: playing C:\Windows\Media\Alarm01.wav asynchronously"
    $player = New-Object System.Media.SoundPlayer 'C:\Windows\Media\Alarm01.wav'
    $player.Play()
    $deadline = (Get-Date).AddSeconds(4)
    $max = 0.0
    while ((Get-Date) -lt $deadline) {
        $v = [AudioPeak]::MaxPeak()
        if ($v -gt $max) { $max = $v }
        Start-Sleep -Milliseconds 150
    }
    "validation max peak: $([math]::Round($max,4))"
    if ($max -lt 0.001) { "VALIDATION FAILED - meter does not see a known sound" } else { "validation OK" }
    exit 0
}

$p = Get-Process CrimsonDesert -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { throw 'CrimsonDesert.exe is not running' }

"pid=$($p.Id) responding=$($p.Responding) cpu=$([math]::Round($p.CPU,0))"
foreach ($line in [AudioPeak]::Peaks()) { $a = $line.Split('|'); "endpoint {0}  peak={1}  ch={2}" -f $a[0], $a[1], $a[2] }

$deadline = (Get-Date).AddSeconds($Seconds)
$max = 0.0
$nonZero = 0
$samples = 0
$series = New-Object System.Collections.Generic.List[string]
while ((Get-Date) -lt $deadline) {
    $v = [AudioPeak]::MaxPeak()
    $samples++
    if ($v -gt 0.0005) { $nonZero++ }
    if ($v -gt $max) { $max = $v }
    $series.Add(('{0:F4}' -f $v))
    Start-Sleep -Milliseconds $IntervalMs
}
"samples=$samples nonzero=$nonZero max=$([math]::Round($max,4))"
"series: " + ($series -join ' ')
if ($nonZero -eq 0) {
    "verdict: SILENT - nothing is being mixed on any active render endpoint"
} else {
    "verdict: AUDIO ACTIVE - something is playing ($nonZero/$samples samples above floor)"
}
