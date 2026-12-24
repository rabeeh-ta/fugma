# Fugma

Figma's older brother: a fast, light Mac app for opening, reading and editing `.fig` files.

**[Meet him](https://rabeeh-ta.github.io/fugma/)**

## Download

[Fugma.dmg](https://github.com/rabeeh-ta/fugma/releases/latest/download/Fugma.dmg), for Macs with an Apple chip and macOS 15 or later. The window that opens shows how to install it.

## Build it yourself

You need an Apple silicon Mac with Apple's command line tools (`xcode-select --install`, Swift 6) and [Homebrew](https://brew.sh).

```
brew install zstd
./build-app.sh
```

The app is written to `build/Fugma.app`. `release/package.sh` turns it into the download. Parts of the code still use its old working name, Tern.

## Status

[STATUS.md](STATUS.md) says what is done, what is half done and what comes next. Working on it with Claude: open the folder and say "Read STATUS.md and continue from there."

Fugma is a personal project. It isn't made by, or connected to, Figma.
