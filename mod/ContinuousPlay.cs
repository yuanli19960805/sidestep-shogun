using System.IO;
using UnityEngine;
using UnityEngine.InputSystem;

public partial class StateLoggerPlugin
{
    private enum AutoplayMode { Off, Standard, Fast }

    private const int StandardDepth = 12;
    private const int FastDepth = 12;
    private static readonly string ControlDirectory = Path.Combine(
        System.Environment.GetFolderPath(System.Environment.SpecialFolder.LocalApplicationData),
        "ShogunShowdownAutoplay");
    private static readonly string StartRequest = Path.Combine(ControlDirectory, "start-cuda.request");
    private static readonly string StartFastRequest = Path.Combine(ControlDirectory, "start-cuda-fast.request");
    private static readonly string LegacyStartRequest = Path.Combine(ControlDirectory, "start.request");
    private static readonly string StopRequest = Path.Combine(ControlDirectory, "stop-cuda.request");
    private bool f9Held, clearingRequests, quitting;
    private static bool nativeUnavailable;

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int key);

    private static bool PhysicalF9(bool fallback)
    {
        if (!nativeUnavailable)
        {
            try { return (GetAsyncKeyState(0x78) & 0x8000) != 0; }
            catch (System.DllNotFoundException) { nativeUnavailable = true; }
            catch (System.EntryPointNotFoundException) { nativeUnavailable = true; }
        }
        return fallback;
    }
    private AutoplayMode autoplayMode;
    private bool previousRunInBackground;
    private float nextRequestCheck;
    private float nextAutomaticAction;
    private int? queuedTileTurn;
    private int queuedTileFrame;

    // A paid tile enters the queue now. CombatManager.Update calls TriggerTurn
    // later in this frame or the next, depending on Unity script order.
    private void NoteQueuedTile(int beforeTurn, bool freePlay)
    {
        if (freePlay || autoplayMode == AutoplayMode.Off || turn != beforeTurn) return;
        queuedTileTurn = beforeTurn;
        queuedTileFrame = Time.frameCount;
        nextAutomaticAction = 0f;
    }

    private static bool IsAutoplayDepth(int depth)
    {
        return depth == StandardDepth;
    }

    // A held F9 must be released before it can trigger another transition.
    // InputSystem also covers short taps between two physical key samples.
    private bool PressedF9(Keyboard keyboard)
    {
        if (!Application.isFocused && autoplayMode == AutoplayMode.Off)
        {
            f9Held = true;
            return false;
        }
        // Unity may freeze its last input frame when the game loses focus.
        bool readUnity = Application.isFocused && keyboard != null;
        bool down = PhysicalF9(readUnity && keyboard[Key.F9].isPressed);
        bool edge = readUnity && keyboard[Key.F9].wasPressedThisFrame;
        bool pressed = !f9Held && (down || edge);
        f9Held = down || edge;
        return pressed;
    }

    private void ClearStarts()
    {
        if (File.Exists(StartFastRequest)) File.Delete(StartFastRequest);
        if (File.Exists(StartRequest)) File.Delete(StartRequest);
        if (File.Exists(LegacyStartRequest)) File.Delete(LegacyStartRequest);
    }

    private bool PauseAutomation(string source)
    {
        clearingRequests = true;
        SetAutoplayMode(AutoplayMode.Off);
        if (source != null) Logger.LogInfo("Autoplay stop received via " + source + ".");
        // Keep the stop marker until any conflicting launcher requests are gone.
        ClearStarts();
        if (File.Exists(StopRequest)) File.Delete(StopRequest);
        clearingRequests = false;
        return false;
    }

    // False also suppresses result dispatch and manual actions for this update.
    private bool ReadContinuousPlayControls()
    {
        if (quitting) return false;
        float now = Time.realtimeSinceStartup;
        Keyboard keyboard = Keyboard.current;
        bool pressed = PressedF9(keyboard);
        if (clearingRequests) return PauseAutomation(null);
        if (pressed && autoplayMode != AutoplayMode.Off) return PauseAutomation("F9");
        if ((autoplayMode != AutoplayMode.Off || pressed || now >= nextRequestCheck) &&
            File.Exists(StopRequest)) return PauseAutomation("stop-cuda.request");
        if (RuntimeEnvironment.PanelOpen())
        {
            // A mod toggle can change combat rules without changing the board.
            // Discard pending, completed and cached answers, preserving F9 mode.
            if (solver.Busy || pendingDepth != 0 || analysis != null) InvalidateAnalysis();
            return false;
        }
        if (analysisMode != AutoplayMode.Off && solver.Busy &&
            (Time.timeScale == 0f || WhyHeroCannotAct() != null)) InvalidateAnalysis();
        if (pressed && Application.isFocused && keyboard != null && !keyboard.ctrlKey.isPressed &&
            !keyboard.altKey.isPressed && !keyboard.shiftKey.isPressed)
        {
            ClearStarts();
            SetAutoplayMode(AutoplayMode.Standard);
            Logger.LogInfo("Autoplay start received via F9.");
        }
        else if (now >= nextRequestCheck)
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
                ClearStarts();
                if (File.Exists(StopRequest)) return PauseAutomation("stop-cuda.request");
                SetAutoplayMode(startFast ? AutoplayMode.Fast : AutoplayMode.Standard);
                Logger.LogInfo("Autoplay start received via launcher.");
            }
        }
        return true;
    }

    private void InvalidateAnalysis()
    {
        solver.Cancel();
        pendingDepth = 0;
        analysisMode = AutoplayMode.Off;
        analysis = null;
    }

    private void OnApplicationQuit()
    {
        quitting = true;
        SetAutoplayMode(AutoplayMode.Off);
    }

    private void SetAutoplayMode(AutoplayMode mode)
    {
        bool changed = autoplayMode != mode;
        if (!changed && mode != AutoplayMode.Off) return;
        if (changed && autoplayMode == AutoplayMode.Off)
        {
            previousRunInBackground = Application.runInBackground;
            Application.runInBackground = true;
        }
        else if (changed && mode == AutoplayMode.Off)
        {
            Application.runInBackground = previousRunInBackground;
        }
        InvalidateAnalysis();
        queuedTileTurn = null;
        pendingGroundPotion = null;
        groundPotionDeadline = 0f;
        nextAutomaticAction = 0f;
        autoplayMode = mode;
        if (!changed) return;
        string status = mode == AutoplayMode.Off ? "paused" :
            (mode == AutoplayMode.Fast ? "ON (fast launcher, depth " + FastDepth + ", up to 800 routes, CUDA)" :
                "ON (F9 CUDA, target of about 5,000 route attempts normally or 50,000 total in danger, up to 24 turns)");
        Logger.LogInfo("Continuous AI " + status + ". F9 toggles combat automation.");
    }

    private void AdvanceContinuousPlay()
    {
        float now = Time.realtimeSinceStartup;
        if (autoplayMode == AutoplayMode.Off || now < nextAutomaticAction || solver.Busy || pendingDepth != 0) return;
        // Only gate the automatic request. If the game drops its one-update
        // signal without triggering a turn, recheck the actual board on frame +2.
        if (queuedTileTurn == turn && unchecked((uint)(Time.frameCount - queuedTileFrame)) <= 1u) return;
        queuedTileTurn = null;
        CombatManager combat = CombatManager.Instance;
        bool resolving = Time.timeScale != 0f && combat != null && combat.CombatInProgress && combat.TurnInProgress;
        nextAutomaticAction = now + (resolving ? 0.05f : 0.35f);
        if (resolving) return;
        // All room and map interactions belong to the player, including
        // single exits and skip buttons. PlayDepth rechecks combat at execution.
        if (Time.timeScale == 0f || WhyHeroCannotAct() != null) return;
        PlayDepth(autoplayMode == AutoplayMode.Fast ? FastDepth : StandardDepth);
    }
}
