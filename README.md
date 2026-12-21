# ZXNEXT-GX4000

The Amstrad GX4000 games console for the ZX Spectrum Next (KS3).

## What's new

- 0.15: the light gun's crosshair shows and moves up and down as well as left and right (the aim's height was lost before, so shots couldn't land). **Fit whole picture** is now the default picture size, and the border is hidden by default.
- 0.14: **Picture > Size: fit whole picture** now works at 50 Hz too (it no longer switches the picture to 60 Hz), and in 15 kHz RGB mode, where it shows the game's whole picture instead of a 320-pixel window.
- 0.13: World of Sports starts: the console now tells a game which kind of interrupt it is handling, as the real one does. **Picture > Size: fit whole picture** now shows the full width too (Crazy Cars 2's logo is complete). The light gun's crosshair is drawn. New default controls: player 1 on the right-hand port, A is Fire 1, B is Fire 2, and no buttons for pause or reset.
- 0.12: new **Picture > Size: fit whole picture** at 720p: games that use the whole screen (Crazy Cars 2's logo, Sonic) are shown complete, scaled to fit and kept in shape. It uses the frame buffer, so the picture runs at 60 Hz.
- 0.11: smooth up-and-down scrolling: the Plus's fine vertical scroll tore the picture every 8 lines (Sonic jumping, Navy Seals' ladders).
- 0.10: Sonic the Hedgehog's title screen and its vertical scrolling are right: the console's DMA pauses were a line too long, which put Sonic's screen splits in the wrong place. DMA sound runs at its proper speed too.
- 0.9: Robocop 2 now shows its title screen, and Sonic the Hedgehog starts its intro instead of the service menu: the console read every button as held after some games' music.
- 0.8: ready for core updates: the core now carries its version number where the Next's firmware can read it. With a future Next firmware update the Next can tell when the core on your SD card is newer than the installed one and offer to update it. The cores-screen picture is tidier too: no white patch inside the pad's cable.
- 0.7: the Next's keyboard now works the Spectrum's way (as on NEXTAmiga), so the N-Go's keyboard, or any keyboard with only the Spectrum's 40 keys, can type everything; see Keyboard below. The old way is **Keyboard > Next keyboard: CPC**. Also fixed: the line of odd colours down the left edge with **Composite blend** on, and the flickering lines at the top with **Rate: 60 Hz**.
- 0.6: the flickering lines at the top of the picture are gone (at 720p, 576p and 480p, 50 Hz). The keyboard now works as the CPC's keyboard, for games that ask for keys (see Keyboard below).
- 0.5: No Exit, Pro Tennis Tour and Switchblade now start (they stopped at a black screen).
- 0.4: new **Picture > Rate** option: 60 Hz through a frame buffer, for monitors that won't show the GX4000's 50 Hz. The default is still 50 Hz, in step with the console.
- 0.3: games start properly (the first instruction of a cartridge was lost); the picture starts at 720p, as the other cores do (576p 50 Hz is still on the Picture page, but some monitors may not show it).
- 0.2: fixed: games now start (0.1 gave no picture at all when a cartridge was loaded).
- 0.1: the first version. The GX4000's hardware sprites, 4096-colour palette, split screen, soft scrolling, raster interrupts and DMA sound are all in. Not yet tested on a Next.

## Installing

Copy the zip's folders to the root of your Next's SD card:
- `machines/gx4000/` holds the core (`core3.bit`, `core.cfg`, `core.nxi`).
- `gx4000/` is for your cartridges.

Then choose **GX4000** from the Next's cores menu.

## SD card files

Put your cartridges in `/gx4000` as `.cpr` files (subfolders are fine). The core keeps its settings there too, in `nextgx4000.cfg`.

## Controls

Mega Drive pads are on by default. To use Atari-style sticks, turn **Controls > Mega Drive pads** off.

Default buttons:

| Pad button | Action |
|---|---|
| A | Fire 1 |
| B | Fire 2 |
| C, X, Y, Z, Start, Mode | nothing (give them Pause or Reset on the Controls page) |

Player 1 is the right-hand joystick port by default (**Controls > Player 1** changes it).

To give an action a different button, open **Controls**, choose the action, press Enter, then press the pad button you want. **Default buttons** puts them all back.

**Light gun** (the Trojan Light Phazer, for Skeet Shoot and The Enforcer): turn on **Machine > Light gun**, aim with a PS/2 mouse and fire with its left button.

**Analogue joystick:** turn on **Machine > Analogue joystick**. Player 1's d-pad, or a PS/2 mouse, then drives it.

**Keyboard:** both players can play on the keyboard, and every key can be changed on the menu's **Keyboard** page. The keys to start with:

| Action | Player 1 | Player 2 |
|---|---|---|
| Up, down, left, right | Cursor keys | W, S, A, D |
| Fire 1 | Space | Left Ctrl |
| Fire 2 | Left Alt | Left Shift |

**The CPC's keys:** for games that ask you to press a key (a number to choose, Space, Enter and so on), the keyboards are also the CPC's keyboard.

A PS/2 keyboard is laid out as a PC's: letters, numbers, Space, Enter, the cursor keys, Esc, Tab, Shift, Ctrl, Caps Lock and Backspace (the CPC's Del). Alt is Copy, Delete is Clr, and the keypad's 0-9, `.` and Enter are the CPC's f0-f9, f. and small Enter.

The Next's keyboard works as on a Spectrum, so the N-Go's keyboard (or any Spectrum-style keyboard with only 40 keys) types everything too. Letters, digits, Space and Enter work as labelled, and:

| Next keys | CPC key |
|---|---|
| Caps Shift + a letter | the capital letter |
| Caps Shift + 5, 6, 7, 8 (or the arrow keys) | the cursor keys |
| Caps Shift + 0 (Delete) | Del |
| Caps Shift + 1 (Edit) | Copy |
| Caps Shift + 2 (Caps Lock) | Caps Lock |
| Caps Shift + 3 (True Video) | Tab |
| Caps Shift + 4 (Inv Video) | Clr |
| Caps Shift + 9 (Graph) | Control |
| Caps Shift + Space (Break) | Esc |
| Symbol Shift + a key | the symbol printed on it: 1 to 0 `! @ # $ % & ' ( ) _`, P `"`, O `;`, Z `:`, C `?`, V `/`, B `*`, N `,`, M `.`, H `^`, J `-`, K `+`, L `=`, R `<`, T `>` |
| Extend (or Caps Shift + Symbol Shift), then 1 to 0 | the CPC's f1 to f9, f0 |
| Extend, then Enter | Opens the menu |
| Extend, then Caps Shift + 0 (Delete) | Clr |
| Extend, then a letter | the other symbols: S `|`, D `\`, F `{`, G `}`, Y `[`, U `]`, H `£`, Space `_` (and the ones above) |

Extend can be pressed and let go before the next key, as on a Spectrum, or held with it. To press Control with another key, keep Caps Shift held: for example Caps Shift + 9, then C.

If you prefer the old way, set **Keyboard > Next keyboard** to *CPC*: Caps Shift is Shift, Symbol Shift is Control, and each key is itself.

The player keys above press their CPC keys too.

| Key | Action |
|---|---|
| F2 | Reset |
| F3 | Pause |
| F6 | Pause and unpause the game |

**Opening the menu:** press F12, the Next's Drive button, Extend + Enter, or Start + Z on a 6-button Mega Drive pad.

Holding the Next's Reset button for 2 seconds returns to the Next.

## The menu

- **Cartridge**: choose a game.
- **Reset the console**: starts the game again.
- **Machine**: the border (shown or hidden), the light gun (its crosshair and aim), the analogue joystick, and whether the game pauses while the menu is open.
- **Controls**: Mega Drive pads, which port is player 1, and the pad buttons' actions.
- **Keyboard**: the keys for each player and for the console, and how the Next's keyboard types (Spectrum or CPC).
- **Picture**: the rate (50 Hz as the GX4000, or 60 Hz through a frame buffer for monitors that need it); the size (at 720p: normal, three times the console's lines, or fit the whole picture to the screen, at 50 or 60 Hz; in RGB mode: normal, or the whole picture); HDMI as 720p (the default), 576p 50 Hz (the GX4000's own speed) or 480p; the 720p shape and sharp pixels; scanlines; composite blend; the VGA connector (31 kHz or 15 kHz RGB); and the picture's position.
- **Sound**: stereo or mono; where the AY's three voices sit (A left, B middle, C right; A left, C middle, B right; or all in the middle); a low-pass filter; HDMI audio on or off.
- **At start**: start the last game, or this menu.

## Credits

- Core for the Next, and its Plus ASIC: Tyke (Retro Port Lab).
- Amstrad CPC parts (Z80, CRTC, gate array, AY, PPI): MiSTer's Amstrad core by Sorgelig and Gyorgy Szombathelyi (gyurco), from CoreAmstrad by Renaud Hélias, with the T80 by Daniel Wallner. GPL.
- Gate array after Gerald's 40010 schematics.
- The Plus ASIC follows the CPCWiki "Arnold V Specs Revised".
- Cores-screen picture: from a photo of the GX4000 by Evan-Amos (Wikimedia Commons, public domain).
