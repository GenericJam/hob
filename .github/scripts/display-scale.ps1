# Sets the scale of the primary display in percent, as the Settings app does: at once, for
# running apps too. Windows documents no way to do it; these two requests are the ones its
# Settings app makes. Fails when the display doesn't end up at that scale.
param([Parameter(Mandatory)][int]$Percent)
$ErrorActionPreference = "Stop"

Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class DisplayScale {
  static readonly int[] Percents = { 100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500 };

  [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
  [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint paths, byte[] path, ref uint modes, byte[] mode, IntPtr topology);
  [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(byte[] packet);
  [DllImport("user32.dll")] static extern int DisplayConfigSetDeviceInfo(byte[] packet);

  static void Check(int error) { if (error != 0) throw new Win32Exception(error); }

  // A request's header: its type, its size and the source of the first active path.
  static byte[] Request(int type, int size, byte[] path) {
    var packet = new byte[size];
    BitConverter.GetBytes(type).CopyTo(packet, 0);
    BitConverter.GetBytes(size).CopyTo(packet, 4);
    Array.Copy(path, 0, packet, 8, 12);
    return packet;
  }

  // The scales are counted from the one Windows recommends: the lowest, now, the highest.
  static int[] Read(byte[] path) {
    var packet = Request(-3, 32, path);
    Check(DisplayConfigGetDeviceInfo(packet));
    return new[] { BitConverter.ToInt32(packet, 20), BitConverter.ToInt32(packet, 24), BitConverter.ToInt32(packet, 28) };
  }

  public static string Set(int percent) {
    const uint activePaths = 2;
    uint paths, modes;
    Check(GetDisplayConfigBufferSizes(activePaths, out paths, out modes));
    var path = new byte[72 * paths];
    var mode = new byte[64 * modes];
    Check(QueryDisplayConfig(activePaths, ref paths, path, ref modes, mode, IntPtr.Zero));
    if (paths == 0) throw new Exception("no active display");

    var before = Read(path);
    int step = Array.IndexOf(Percents, percent) + before[0];
    if (Array.IndexOf(Percents, percent) < 0 || step > before[2])
      throw new Exception("this display goes up to " + Percents[before[2] - before[0]] + " %");
    var request = Request(-4, 24, path);
    BitConverter.GetBytes(step).CopyTo(request, 20);
    Check(DisplayConfigSetDeviceInfo(request));

    var after = Read(path);
    if (after[1] != step) throw new Exception("the display kept its scale");
    return "display scale: " + Percents[before[1] - before[0]] + " % -> " + Percents[after[1] - after[0]] + " %";
  }
}
"@

[DisplayScale]::Set($Percent)
