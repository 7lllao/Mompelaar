# Mompelaar

**Mumble in, sentences out.** Dictation for the Mac that stays on your Mac.

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="images/idea-still.png">
  <img src="images/idea.png" width="800" alt="Mumbled words slide into a paper cup, travel along a vibrating string, and come out as a clear sentence.">
</picture>

Press a shortcut, speak, press it again, and your words appear in the text field you were in.
[Whisper](https://github.com/ggml-org/whisper.cpp) recognises the speech on your own computer, so no voice and no text go to a cloud
service. *Mompelaar* is Dutch for someone who mumbles.

**[Install](#install)** · [Dictate](#dictate) · [Your phone](#your-phone-as-a-microphone) · [Privacy](#privacy) · [Build it yourself](#build-it-yourself)

## Start talking, and carry on with something else

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="images/dictate-still.png">
  <img src="images/dictate.png" width="800" alt="Someone dictates into a note, opens a train timetable while still speaking, and the text appears in the note behind it.">
</picture>

The text goes to the field where you started, even if another window is in front by then. A small strip shows that the app is
listening: a stop button, a string that moves with your voice, and the time.

- **Works in most text fields**, including browsers, chat apps and terminals. It never presses Enter for you.
- **Recognises while you speak**, so after you stop only the last bit is left.
- **100 languages**, chosen automatically or by you. The app itself speaks English and Dutch.
- **Small:** about 11 MB. You choose a speech model in the app, which is a separate download of 0.5 to 3.1 GB.

## Or use your phone

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="images/phone-still.png">
  <img src="images/phone.png" width="800" alt="Someone records on a phone. The recording travels to the Mac, where the text appears in a small strip, ready to copy.">
</picture>

Speak into your phone and your own Mac does the listening, through your own network. On the phone it
is just a web page. [How it works](#your-phone-as-a-microphone).

## What you need

- A Mac with an Apple chip (M1 or newer) and macOS 14 or newer.
- 1 to 4.5 GB of free memory while you dictate, depending on the model. The memory is free again after each dictation.

So far it has only been tried on an M4 Pro with macOS 26. Reports from other Macs are welcome.

## Install

1. Download `Mompelaar.zip` from the [Releases page](https://github.com/7lllao/Mompelaar/releases), open it, and move **Mompelaar** to
   your Applications folder.
2. Open Mompelaar. macOS says that it cannot check the app. Close that message.
3. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**. Confirm it once more.

You do this once. macOS asks because this app does not come from a paid Apple developer account, so Apple has not checked it. If you
would rather not trust a download, you can [build it yourself](#build-it-yourself).

The app then helps you with the rest:

- **Access.** *Microphone* to hear you, and *Accessibility* to put the text in the field you chose.
- **Dictations.** How long your texts are kept, and in which folder.
- **A model.** *large-v3* makes the fewest mistakes. *large-v3-turbo-q5_0* is smaller and faster, and a good choice for a Mac with
  little memory.

![Choosing a Whisper model: large-v3, large-v3-turbo, large-v3-turbo-q5_0 or small, each with its size and memory](images/models.png)

## Dictate

1. Put the cursor in a text field.
2. Press **⌃⌥⌘D** and speak. A small strip appears at the top right.
3. Press **⌃⌥⌘D** again. The text appears where your cursor was.

**Escape** cancels. If the text cannot be inserted, it stays in the strip and you can copy it. The last text is always available with
the copy button, also after a crash. You can choose another shortcut under **Settings → General**.

Some apps do not tell macOS about their text field. The strip then says *Blind input*, and the app types into the window you were in
without being able to check the result.

## Your phone as a microphone

Under **Settings → Phone** the app can serve a small page that you open on your phone. You speak into the phone, and your Mac
recognises it. The guide in the app sets it up with [Tailscale](https://tailscale.com), or with your own web server if it has https.
Phones refuse the microphone without https.

With Tailscale, the name of your Mac ends up in a public list of certificates. The page itself does not become public.

## Privacy

- Speech recognition happens on your Mac. There is no account and no usage tracking.
- The app only goes online when you click to download a model from
  [Hugging Face](https://huggingface.co/ggerganov/whisper.cpp). It checks the file afterwards.
- The page for your phone is off until you turn it on, and asks for a key.
- The sound is deleted as soon as the text is there, also when you record with your phone. If recognition fails, the sound stays for
  one day, so you do not lose what you said. The app deletes it after that, the next time it is open.
- Your texts and settings are in `~/Library/Application Support/Mompelaar`. Models are in
  `~/Library/Application Support/whisper.cpp/models`. To remove everything, delete the app and those folders.

## Build it yourself

You need the Apple Command Line Tools (`xcode-select --install`) and [CMake](https://cmake.org).

```sh
python3 scripts/build.py                        # the app appears in .build/Mompelaar.app
python3 scripts/installeer.py                   # builds it and puts it in Applications
python3 -B -m unittest discover -s tests        # all tests; no microphone and no model needed
```

The first build downloads one fixed version of whisper.cpp from GitHub. macOS sees each version you build as a new app, and asks for
access again. To avoid that, make a code-signing certificate called `Mompelaar` in Keychain Access; `installeer.py` then uses it.

## Free and open source

Mompelaar is free and stays free. If someone made you pay for it, they are not the maker.

You may use it, change it, and share it, under the [MIT license](LICENSE).

## Thanks

- [whisper.cpp](https://github.com/ggml-org/whisper.cpp) by the ggml authors, MIT license.
- [Whisper](https://github.com/openai/whisper) by OpenAI, MIT license.
- [Silero VAD](https://github.com/snakers4/silero-vad), which finds the pauses, MIT license.

Built with help from [Claude](https://claude.com/claude-code), the AI model by Anthropic.
