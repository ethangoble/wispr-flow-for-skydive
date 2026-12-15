# Wispr Flow for Skydive

Hold a shortcut to dictate into your open Skydive chat from another app. You can keep your usual Wispr Flow shortcut for everything else.

**[Download ZIP for Mac](https://github.com/ethangoble/wispr-flow-for-skydive/releases/latest/download/wispr-flow-for-skydive.zip)**

## What you need

- A Mac running macOS 13 or later with a compatible version of Skydive.
- Xcode or the Command Line Tools. To install the tools, run `xcode-select --install` in Terminal.
- Wispr Flow set up and working on your Mac.

## Setup

1. Double-click the ZIP in Downloads if your browser hasn't already unzipped it.
2. Open Terminal and go to the unzipped folder.

   ```sh
   cd ~/Downloads/wispr-flow-for-skydive
   ```

3. Run the setup script.

   ```sh
   bash setup.sh
   ```

4. In **Wispr Flow → Shortcuts → Push to talk**, find a keyboard shortcut that uses `fn` alone or two or three modifier keys. If you only have a mouse binding, click **+** to add a keyboard shortcut and keep your mouse binding.
5. In Terminal, **type the shortcut name** (for example, `fn` or `control+option`) and press Return. Don't press the shortcut itself.
6. Type `m` and press Return to set up a spare mouse button. For a keyboard shortcut, type an unused combination like `command+shift+9` instead. Use different modifiers from your Wispr shortcut.
7. For mouse setup, quit Wispr Flow from the menu bar. Return to Terminal and press Return. When prompted, press and release the spare button once. No extra Return is needed.
8. Check the shortcuts, type `y` and press Return to save. Reopen Wispr Flow.

> Example: Keep Mouse 5 in Wispr Flow for normal dictation. Record Mouse 4 in Terminal for Skydive. Leave Mouse 4 unassigned in Wispr Flow.

## Test it

1. Open a chat in Skydive.
2. In the same Terminal window, run the preview.

   ```sh
   bash setup.sh preview
   ```

3. Confirm your shortcuts and allow focus switching.
4. Switch to another app and hold your Skydive shortcut. Check that the text cursor appears in the right chat box. Preview doesn't start Wispr Flow.
5. Release the shortcut, return to Terminal and press **Ctrl+C** to stop.

## Use it

Once the preview works, run this command and follow the prompts.

```sh
bash setup.sh run
```

1. Leave Terminal running and hold your Skydive shortcut.
2. Wait for Wispr Flow to start recording.
3. Speak, then let go.
4. Keep the Skydive chat box focused until your text appears. Switching apps too soon can put the text in the wrong place.

Your mouse pointer stays put. To stop the helper, press **Ctrl+C** in Terminal.

## Change your shortcuts

Stop the helper and run `bash setup.sh` again. Your settings are saved in `local.conf`.

## Updates

Updates are manual. Stop the helper and download the new ZIP. To keep your shortcuts, copy `local.conf` into the new folder. Run `bash setup.sh` there.

## If it doesn't start

- Go to **System Settings → Privacy & Security**. Check that Terminal is enabled under both **Accessibility** and **Input Monitoring**.
- Run `.build/skydive doctor` in the project folder to check permissions and see whether the helper can find the Skydive chat box.
- If you're unsure which mouse button to use, run `.build/skydive buttons` and press it. The helper displays button numbers for 15 seconds. The button's usual action still runs.
