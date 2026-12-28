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
    private bool clearingRequests, quitting;
    private KeyLatch combatKey, runKey;
    private static bool nativeUnavailable;

    // Keep the input listener alive across the title-to-combat transition
    // even on a fresh BepInEx installation with a visible manager object.
    private void OnEnable()
    {
        gameObject.hideFlags = HideFlags.HideAndDontSave;
        DontDestroyOnLoad(gameObject);
    }

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int key);

    private static bool Physical(int key, bool fallback)
    {
        if (!nativeUnavailable)
        {
            try { return (GetAsyncKeyState(key) & 0x8000) != 0; }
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
    private int lastSolverFrame = -1;

    // A paid tile may start its turn on the next frame.
    private void NoteQueuedTile(int beforeTurn, bool freePlay)
    {
        if (freePlay || !autoplay || turn != beforeTurn) return;
        queuedTileTurn = beforeTurn;
        queuedTileFrame = Time.frameCount;
        nextAutomaticAction = 0f;
    }

    private void OnApplicationFocus(bool focused)
    {
        if (!focused) combatKey.FocusGuard = runKey.FocusGuard = true;
    }

    // A late Unity input frame and the native key-down can describe one tap.
    // If we regain focus with a key held, wait for release before starting.
    private struct KeyLatch
    {
        public bool FocusGuard;
        private bool held, unityHeld;

        public bool Pressed(Keyboard keyboard, Key key, int vk, bool canStop)
        {
            bool read = Application.isFocused && keyboard != null;
            bool unity = read && keyboard[key].isPressed;
            bool down = Physical(vk, unity);
            bool edge = read && keyboard[key].wasPressedThisFrame;
            bool released = read && keyboard[key].wasReleasedThisFrame;
            bool unityPress = edge && (!held || (unityHeld && released));
            bool nativePress = down && (!held || (released && !unity));
            held = unity || (down && !(released && unityPress));
            unityHeld = unity;
            if (!Application.isFocused) FocusGuard = true;
            bool blocked = FocusGuard && !canStop;
            if (Application.isFocused && !down && !unity) FocusGuard = false;
            return (unityPress || nativePress) && !blocked;
        }

        public bool StopBeforeInput(int vk)
        {
            if (held || !Physical(vk, false)) return false;
            held = true;
            unityHeld = false;
            return true;
        }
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
        if (combatKey.StopBeforeInput(0x78)) return PauseAutomation("F9");
        if (fullRun && runKey.StopBeforeInput(0x7a)) return PauseAutomation("F11");
        return true;
    }

    // Returning false blocks both submission and dispatch for this frame.
    private bool ReadContinuousPlayControls()
    {
        if (quitting) return false;
        float now = Time.realtimeSinceStartup;
        Keyboard keyboard = Keyboard.current;
        bool combatPress = combatKey.Pressed(keyboard, Key.F9, 0x78, autoplay);
        bool runPress = runKey.Pressed(keyboard, Key.F11, 0x7a, fullRun);
        bool pressed = combatPress || runPress;
        if (clearingRequests) return PauseAutomation(null);
        if (combatPress && autoplay) return PauseAutomation("F9");
        if (runPress && fullRun) return PauseAutomation("F11");
        if ((autoplay || pressed || now >= nextRequestCheck) &&
            File.Exists(StopRequest)) return PauseAutomation("stop-cuda.request");
        if (RuntimeEnvironment.PanelOpen())
        {
            // A mod change can invalidate a decision without changing the board.
            if (solver.Busy) solver.Cancel();
            return false;
        }
        if (solver.Busy)
        {
            lastSolverFrame = Time.frameCount;
            if (Time.timeScale == 0f || WhyHeroCannotAct(true) != null) solver.Cancel();
        }
        if (pressed && Application.isFocused && keyboard != null && !keyboard.ctrlKey.isPressed &&
            !keyboard.altKey.isPressed && !keyboard.shiftKey.isPressed)
        {
            if (File.Exists(StartRequest)) File.Delete(StartRequest);
            if (File.Exists(StopRequest)) return PauseAutomation("stop-cuda.request");
            if (combatPress) SetAutoplay(true, "F9");
            else StartFullRun("F11");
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
        return !fullRun || TickFullRun();
    }

    private void OnApplicationQuit()
    {
        quitting = true;
        SetAutoplay(false, "quit");
    }

    private void SetAutoplay(bool enabled, string source)
    {
        if (!enabled && fullRun) EndFullRun();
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
        // A new session or a mode change invalidates prepared commands.
        if (changed) ++combatEpoch;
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
        // A submitted command can change the board later in this frame.
        if (!autoplay || lastSolverFrame == Time.frameCount || now < nextAutomaticAction || solver.Busy) return;
        // Recheck the board after the deferred turn has had a frame to start.
        if (queuedTileTurn == turn && unchecked((uint)(Time.frameCount - queuedTileFrame)) <= 1u) return;
        if (queuedTileTurn.HasValue) pendingActionSource = null;
        queuedTileTurn = null;
        if (ReadyCombat() == null) return;
        if (!ReadyForCommand())
        {
            nextAutomaticAction = now + 0.04f;
            return;
        }
        nextAutomaticAction = 0f;
        StartAnalysis();
    }
}
