// SPDX-License-Identifier: MIT
using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;

// Accessed on the bridge's background thread, one board at a time.
// No shell, network listener, credential, global mutex, or shared temporary file.
internal static class CudaWorker
{
    private static readonly object Gate = new object();
    private const int Limit = 4 * 1024 * 1024;
    private static SolverProcessJob lifetime;
    private static Process worker;

    private static void Start(string root)
    {
        if (lifetime == null) lifetime = SolverProcessJob.Create();
        string executable = Path.Combine(root, @"python\python.exe");
        string script = Path.Combine(root, @"solver\sidestep_worker.py");
        if (!File.Exists(executable) || !File.Exists(script))
            throw new FileNotFoundException("Install Sidestep before starting the worker.");
        var info = new ProcessStartInfo(executable, "-I -B -X utf8 \"" + script + "\" --stdio");
        info.WorkingDirectory = root;
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.RedirectStandardInput = true;
        info.RedirectStandardOutput = true;
        info.RedirectStandardError = true;
        worker = Process.Start(info);
        if (worker == null) throw new IOException("Could not start the CUDA worker.");
        lifetime.Assign(worker);
        worker.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs arg) { };
        worker.BeginErrorReadLine();
    }

    private static byte[] ReadExact(Stream stream, int size)
    {
        if (size <= 0 || size > Limit) throw new InvalidDataException("Invalid reply size.");
        byte[] data = new byte[size];
        for (int i = 0; i < size; )
        {
            int read = stream.Read(data, i, size - i);
            if (read == 0) throw new EndOfStreamException("The local solver exited.");
            i += read;
        }
        return data;
    }

    private static void Stop(Process p)
    {
        if (p == null) return;
        try { if (!p.HasExited) p.Kill(); } catch (InvalidOperationException) { }
        catch (System.ComponentModel.Win32Exception) { }
    }

    private static void Reset()
    {
        Stop(worker);
        if (worker != null) worker.Dispose();
        worker = null;
    }

    internal static string Exchange(string folder, string board, Func<bool> cancelled)
    {
        lock (Gate)
        {
            if (cancelled()) throw new OperationCanceledException();
            try
            {
                if (worker == null || worker.HasExited)
                {
                    Reset();
                    Start(folder);
                }
                Process current = worker;
                object timeoutGate = new object();
                bool done = false;
                Stopwatch clock = Stopwatch.StartNew();
                using (var watchdog = new Timer(delegate(object _)
                {
                    lock (timeoutGate)
                    {
                        // Never wait for this process on Unity's main thread.
                        if (!done && (cancelled() || clock.ElapsedMilliseconds >= 60000))
                        {
                            Stop(current);
                            done = true;
                        }
                    }
                }, null, 50, 50))
                {
                    try
                    {
                        byte[] raw = Encoding.UTF8.GetBytes(board);
                        if (raw.Length == 0 || raw.Length > Limit) throw new InvalidDataException("Invalid board size.");
                        Stream input = current.StandardInput.BaseStream;
                        Stream output = current.StandardOutput.BaseStream;
                        input.Write(BitConverter.GetBytes(raw.Length), 0, 4);
                        input.Write(raw, 0, raw.Length);
                        input.Flush();
                        int length = BitConverter.ToInt32(ReadExact(output, 4), 0);
                        string answer = Encoding.UTF8.GetString(ReadExact(output, length));
                        if (!answer.StartsWith("ERROR ", StringComparison.Ordinal) &&
                            (!answer.StartsWith("VERSION CUDA ", StringComparison.Ordinal) ||
                             !answer.Contains("\nANALYSIS {") || !answer.Contains("\nREPORT\n")))
                            throw new InvalidDataException("Malformed CUDA reply.");
                        lock (timeoutGate)
                        {
                            if (done || cancelled()) throw new OperationCanceledException();
                            done = true;
                        }
                        return answer;
                    }
                    finally { lock (timeoutGate) done = true; }
                }
            }
            catch
            {
                Reset();
                throw;
            }
        }
    }
}
