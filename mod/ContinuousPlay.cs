using System.IO;
using UnityEngine;
using UnityEngine.InputSystem;

public partial class StateLoggerPlugin
{
    private enum AutoplayMode { Off, Standard, Fast }

    private const int StandardDepth = 10;
    private const int FastDepth = 12;
    private static readonly string ControlDirectory = Path.Combine(
        System.Environment.GetFolderPath(System.Environment.SpecialFolder.LocalApplicationData),
        "ShogunShowdownAutoplay");
    private static readonly string StartRequest = Path.Combine(ControlDirectory, "start-cuda.request");
    private static readonly string StartFastRequest = Path.Combine(ControlDirectory, "start-cuda-fast.request");
    private static readonly string LegacyStartRequest = Path.Combine(ControlDirectory, "start.request");
    private AutoplayMode autoplayMode;
    private bool previousRunInBackground;
    private float nextRequestCheck;
    private float nextAutomaticAction;

    private static bool IsAutoplayDepth(int depth)
    {
        return depth == StandardDepth || depth == FastDepth;
    }

    private void ReadContinuousPlayControls()
    {
        float now = Time.realtimeSinceStartup;
        if (RuntimeEnvironment.PanelOpen()) return;
        if (now >= nextRequestCheck)
        {
            nextRequestCheck = now + 0.4f;
            bool startFast = File.Exists(StartFastRequest);
            if (startFast || File.Exists(StartRequest) || File.Exists(LegacyStartRequest))
            {
                if (startFast)
                {
                    System.DateTime fastTime = File.GetLastWriteTimeUtc(StartFastRequest);
                    startFast = fastTime >= File.GetLastWriteTimeUtc(StartRequest) &&
                        fastTime >= File.GetLastWriteTimeUtc(LegacyStartRequest);
                }
                File.Delete(StartFastRequest);
                File.Delete(StartRequest);
                File.Delete(LegacyStartRequest);
                SetAutoplayMode(startFast ? AutoplayMode.Fast : AutoplayMode.Standard);
            }
        }

        Keyboard keyboard = Keyboard.current;
        if (keyboard == null) return;
        if (keyboard[Key.F9].wasPressedThisFrame && !keyboard.ctrlKey.isPressed &&
            !keyboard.altKey.isPressed && !keyboard.shiftKey.isPressed)
            SetAutoplayMode(autoplayMode == AutoplayMode.Off ? AutoplayMode.Standard : AutoplayMode.Off);
    }

    private void SetAutoplayMode(AutoplayMode mode)
    {
        if (autoplayMode == mode) return;
        if (autoplayMode == AutoplayMode.Off)
        {
            previousRunInBackground = Application.runInBackground;
            Application.runInBackground = true;
        }
        else if (mode == AutoplayMode.Off)
        {
            Application.runInBackground = previousRunInBackground;
        }
        pendingGroundPotion = null;
        autoplayMode = mode;
        pendingDepth = 0;
        analysis = null;
        string status = mode == AutoplayMode.Off ? "paused" :
            (mode == AutoplayMode.Fast ? "ON (fast launcher, depth " + FastDepth + ", up to 800 routes, CUDA)" :
                "ON (F9 depth " + StandardDepth + ", up to 3600 routes, CUDA)");
        Logger.LogInfo("Continuous AI " + status + ". F9 toggles combat automation.");
    }

    private void AdvanceContinuousPlay()
    {
        float now = Time.realtimeSinceStartup;
        if (autoplayMode == AutoplayMode.Off || now < nextAutomaticAction || solver.Busy || pendingDepth != 0) return;
        nextAutomaticAction = now + 0.35f;
        // All room and map interactions belong to the player, including
        // single exits and skip buttons. PlayDepth rechecks combat at execution.
        if (Time.timeScale == 0f || WhyHeroCannotAct() != null) return;
        PlayDepth(autoplayMode == AutoplayMode.Fast ? FastDepth : StandardDepth);
    }
}
