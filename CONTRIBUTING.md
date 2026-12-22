# Contributing

Reports and changes are welcome. This is a small project by one person, so an answer can take a while.

## Reporting a problem

Mention your Mac, your macOS version, the version of Mompelaar (under **Settings → About**), the app you were dictating in, and what
you saw. Please do not attach recordings or dictated texts that you would not want to be public.

## Changing something

- For anything larger than a small repair, open an issue first, so you do not do work for nothing.
- Keep it simple. The app uses only what macOS offers, plus whisper.cpp. New dependencies need a very good reason.
- Keep files under 300 lines, and start each one with the short summary that the other files have.
- Add or change a test, and run all of them: `python3 -B -m unittest discover -s tests`.
- Tests never use a real microphone, a real model or someone's own data.
- What you send in comes under the same [MIT license](LICENSE) as the rest.

Codes such as `B27` in the summaries point to the maker's own list of decisions, which is not part of this repository. Some file
names and messages in `scripts/` and `tests/` are Dutch.

## Adding a language

Copy `resources/nl.lproj` to a folder with the language code, such as `de.lproj`, and translate the right-hand side of
`Localizable.strings` and `InfoPlist.strings`. `tests/test_settings.py` tells you which texts are missing.
