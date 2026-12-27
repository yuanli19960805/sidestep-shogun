using System.IO;
using UnityEngine;
using UnityEngine.InputSystem;

public partial class StateLoggerPlugin
{
    private bool autoplay;
    private static readonly string ControlDirectory = Path.Combine(
        System.Environment.GetFolderPath(System.Environment.SpecialFolder.LocalApplicationData),
        "ShogunShowdownAutoplay");
    private static readonly string StartRequest = Path.Combine(ControlDirectory, "start-cuda.request");
    private static readonly string StopRequest = Path.Combine(ControlDirectory, "stop-cuda.request");
    private bool f9Held, f9UnityHeld, f9FocusGuard, clearingRequests, quitting;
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
    private bool previousRunInBackground;
    private float nextRequestCheck;
    private float nextAutomaticAction;
    private int? queuedTileTurn;
    private int queuedTileFrame;

    // A paid tile may start its turn on the next frame.
    private void NoteQueuedTile(int beforeTurn, bool freePlay)
    {
        if (freePlay || !autoplay || turn != beforeTurn) return;
        queuedTileTurn = beforeTurn;
        queuedTileFrame = Time.frameCount;
        nextAutomaticAction = 0f;
    }

    // Focus can change between input samples.
    private void OnApplicationFocus(bool focused)
    {
        if (!focused) f9FocusGuard = true;
    }

    // Latch only a held key so consecutive taps remain distinct.
    private bool PressedF9(Keyboard keyboard)
    {
        // Unity may freeze its last input frame when the game loses focus.
        bool readUnity = Application.isFocused && keyboard != null;
        bool unityDown = readUnity && keyboard[Key.F9].isPressed;
        bool down = PhysicalF9(unityDown);
        bool edge = readUnity && keyboard[Key.F9].wasPressedThisFrame;
        bool released = readUnity && keyboard[Key.F9].wasReleasedThisFrame;
        // Unity can report the same press one frame after the native poll.
        bool newUnityPress = edge && (!f9Held || (f9UnityHeld && released));
        // A new native press can follow a release in the same frame.
        bool newNativePress = down && (!f9Held || (released && !unityDown));
        bool pressed = newUnityPress || newNativePress;
        f9Held = unityDown || (down && !(released && newUnityPress));
        f9UnityHeld = unityDown;
        if (!Application.isFocused) f9FocusGuard = true;
        bool blockStart = f9FocusGuard && !autoplay;
        if (Application.isFocused && !down && !unityDown) f9FocusGuard = false;
        return pressed && !blockStart;
    }

    // Discard stale markers after the launcher's startup window.
    private static bool TakeStart()
    {
        if (!File.Exists(StartRequest)) return false;
        try
        {
            // Allow a stop request to remove the marker while it is open.
            using (File.Open(StartRequest, FileMode.Open, FileAccess.Read, FileShare.Delete))
            {
                System.DateTime stamp = File.GetLastWriteTimeUtc(StartRequest);
                double age = (System.DateTime.UtcNow - stamp).TotalSeconds;
                File.Delete(StartRequest);
                return age >= -2 && age < 180;
            }
        }
        catch (IOException) { return false; } // The marker may be in use or already gone.
    }

    private bool PauseAutomation(string source)
    {
        clearingRequests = true;
        SetAutoplay(false, source);
        // Clear the start request first so a stop always wins.
        if (File.Exists(StartRequest)) File.Delete(StartRequest);
        if (File.Exists(StopRequest)) File.Delete(StopRequest);
        clearingRequests = false;
        return false;
    }

    // Check for a stop before every input, including free queue edits.
    private bool MaySubmit()
    {
        if (!autoplay || quitting || clearingRequests) return false;
        if (File.Exists(StopRequest)) return PauseAutomation("stop-cuda.request");
        if (!f9Held && PhysicalF9(false))
        {
            f9Held = true;
            f9UnityHeld = false;
            return PauseAutomation("F9");
        }
        return true;
    }

    // Returning false blocks both submission and dispatch for this frame.
    private bool ReadContinuousPlayControls()
    {
        if (quitting) return false;
        float now = Time.realtimeSinceStartup;
        Keyboard keyboard = Keyboard.current;
        bool pressed = PressedF9(keyboard);
        if (clearingRequests) return PauseAutomation(null);
        if (pressed && autoplay) return PauseAutomation("F9");
        if ((autoplay || pressed || now >= nextRequestCheck) &&
            File.Exists(StopRequest)) return PauseAutomation("stop-cuda.request");
        if (RuntimeEnvironment.PanelOpen())
        {
            // A mod change can invalidate a decision without changing the board.
            if (solver.Busy) solver.Cancel();
            return false;
        }
        if (solver.Busy && (Time.timeScale == 0f || WhyHeroCannotAct() != null)) solver.Cancel();
        if (pressed && Application.isFocused && keyboard != null && !keyboard.ctrlKey.isPressed &&
            !keyboard.altKey.isPressed && !keyboard.shiftKey.isPressed)
        {
            if (File.Exists(StartRequest)) File.Delete(StartRequest);
            if (File.Exists(StopRequest)) return PauseAutomation("stop-cuda.request");
            SetAutoplay(true, "F9");
        }
        else if (now >= nextRequestCheck)
        {
            nextRequestCheck = now + 0.4f;
            if (TakeStart())
            {
                if (File.Exists(StopRequest)) return PauseAutomation("stop-cuda.request");
                SetAutoplay(true, "launcher");
            }
        }
        return true;
    }

    private void OnApplicationQuit()
    {
        quitting = true;
        SetAutoplay(false, "quit");
    }

    private void SetAutoplay(bool enabled, string source)
    {
        bool changed = autoplay != enabled;
        if (!changed && enabled) return;
        if (enabled)
        {
            previousRunInBackground = Application.runInBackground;
            Application.runInBackground = true;
        }
        else if (changed)
        {
            Application.runInBackground = previousRunInBackground;
        }
        solver.Cancel();
        queuedTileTurn = null;
        pendingActionSource = null;
        pendingGroundPotion = null;
        groundPotionDeadline = 0f;
        nextAutomaticAction = 0f;
        autoplay = enabled;
        if (changed) Logger.LogInfo("Continuous AI " + (enabled ? "ON" : "paused") + " via " + source + ".");
    }

    private void AdvanceContinuousPlay()
    {
        float now = Time.realtimeSinceStartup;
        if (!autoplay || now < nextAutomaticAction || solver.Busy) return;
        // Recheck the board after the deferred turn has had a frame to start.
        if (queuedTileTurn == turn && unchecked((uint)(Time.frameCount - queuedTileFrame)) <= 1u) return;
        if (queuedTileTurn.HasValue) pendingActionSource = null;
        queuedTileTurn = null;
        CombatManager combat = CombatManager.Instance;
        bool resolving = Time.timeScale != 0f && combat != null && combat.CombatInProgress && combat.TurnInProgress;
        nextAutomaticAction = now + (resolving ? 0.05f : 0.35f);
        if (resolving) return;
        // Leave room and map choices to the player.
        if (!ReadyForCommand()) return;
        StartAnalysis();
    }
}
