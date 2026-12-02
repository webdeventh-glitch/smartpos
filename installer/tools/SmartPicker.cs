using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace SmartPicker {
    static class Program {
        [DllImport("user32.dll")]
        private static extern bool AllowSetForegroundWindow(int dwProcessId);

        [DllImport("user32.dll")]
        private static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern bool IsWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);

        private const int VK_LBUTTON = 0x01;

        private static void WaitForMouseRelease() {
            for (int i = 0; i < 35; i++) {
                if ((GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) {
                    break;
                }
                Thread.Sleep(10);
            }
        }

        private static void HandOffForeground(IntPtr ownerHwnd, int ownerPid) {
            if (ownerPid > 0) {
                try { AllowSetForegroundWindow(ownerPid); } catch {}
            }
            if (ownerHwnd != IntPtr.Zero) {
                try {
                    if (IsWindow(ownerHwnd)) {
                        SetForegroundWindow(ownerHwnd);
                    }
                } catch {}
            }
        }

        [STAThread]
        static void Main(string[] args) {
            IntPtr ownerHwnd = IntPtr.Zero;
            int ownerPid = 0;

            if (args.Length > 2) {
                long rawHwnd;
                if (long.TryParse(args[2], out rawHwnd) && rawHwnd != 0) {
                    ownerHwnd = new IntPtr(rawHwnd);
                }
            }
            if (args.Length > 3) {
                int.TryParse(args[3], out ownerPid);
            }

            try {
                try { Console.OutputEncoding = Encoding.UTF8; } catch {}
                Application.EnableVisualStyles();

                using (var form = new Form()) {
                    form.ShowInTaskbar = false;
                    form.FormBorderStyle = FormBorderStyle.None;
                    form.StartPosition = FormStartPosition.Manual;
                    form.Left = -32000;
                    form.Top = -32000;
                    form.Width = 1;
                    form.Height = 1;
                    form.Opacity = 0.0;
                    form.TopMost = true;
                    form.Show();
                    form.Activate();

                    using (var dialog = new OpenFileDialog()) {
                        dialog.Title = args.Length > 0 && !string.IsNullOrEmpty(args[0])
                            ? args[0]
                            : "Select File";
                        dialog.Filter = args.Length > 1 && !string.IsNullOrEmpty(args[1])
                            ? args[1]
                            : "Image Files (*.png;*.jpg;*.jpeg;*.webp;*.bmp)|*.png;*.jpg;*.jpeg;*.webp;*.bmp|All Files (*.*)|*.*";
                        dialog.Multiselect = false;
                        dialog.RestoreDirectory = true;
                        dialog.AutoUpgradeEnabled = true;

                        if (dialog.ShowDialog(form) == DialogResult.OK) {
                            Console.Write(dialog.FileName);
                            Console.Out.Flush();
                        }
                    }

                    // Wait for mouse button release BEFORE closing the helper form
                    // so double-clicking a file never leaks an orphan WM_LBUTTONUP
                    // into FLUTTERVIEW.
                    WaitForMouseRelease();

                    // Legally hand Windows foreground rights back to SmartPOS while
                    // this process still holds foreground ownership.
                    HandOffForeground(ownerHwnd, ownerPid);

                    form.Close();
                }
            } catch {
                HandOffForeground(ownerHwnd, ownerPid);
            }
        }
    }
}
