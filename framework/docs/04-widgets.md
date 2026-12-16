# 04 Components

Every UI component has its own header, source file and doc page, each with an example and screenshots taken on
an Apple TV (see [images/README.md](images/README.md)). `#import "FRKit.h"` for all of them, or one
header, e.g. `#import "UI/FRKGrid.h"`.

| Component | Header | What it is | Doc |
|---|---|---|---|
| `FRKScreen` | `UI/FRKScreen.h` | base screen: keys, hooks, spinner, notice, toast | [Screen](components/Screen.md) |
| `FRKImages` | `UI/FRKImages.h` | async image loader, memory and disk cache | [Images](components/Images.md) |
| `FRKRows` | `UI/FRKRows.h` | highlighted list of rows | [Rows](components/Rows.md) |
| `FRKMenu` | `UI/FRKMenu.h` | option list screen with live values | [Menu](components/Menu.md) |
| `FRKKeyboard` | `UI/FRKKeyboard.h` | on-screen keyboard (also Bluetooth and Remote app) | [Keyboard](components/Keyboard.md) |
| `FRKPinPad` | `UI/FRKPinPad.h` | PIN verify / new PIN | [PinPad](components/PinPad.md) |
| `FRKTile` | `UI/FRKTile.h` | artwork tile: title, subtitle, progress, badge | [Tile](components/Tile.md) |
| `FRKGrid` | `UI/FRKGrid.h` | paged poster grid | [Grid](components/Grid.md) |
| `FRKShelves` | `UI/FRKShelf.h` | stacked horizontal shelves of tiles | [Shelves](components/Shelves.md) |
| `FRKTextField` | `UI/FRKTextField.h` | single-line text field | [TextField](components/TextField.md) |
| `FRKSlider` | `UI/FRKSlider.h` | value slider | [Slider](components/Slider.md) |
| `FRKDialog` | `UI/FRKDialog.h` | alert, confirm and form dialog | [Dialog](components/Dialog.md) |
| `FRKPlayer` | `UI/FRKPlayer.h` | video player, controls can be hidden | [Player](components/Player.md) |
| `FRKAppliance` | `UI/FRKAppliance.h` | main-menu entry | [Appliance](components/Appliance.md) |

`UI/FRKUI.h` is the umbrella that imports all of them.

## The gallery

`framework/example/` is an appliance that shows every component. Its menu lists the components; under each is
one scene per feature (`framework/example/src/Scenes.m`). The same scenes produce the screenshots. Run one
directly from the Mac with the debug channel: `scene <id>` (see [08-debugging.md](08-debugging.md)).

## Which one do I use?

- A list of options or settings: `FRKMenu`. A list inside your own layout: `FRKRows`.
- A wall of artwork, thousands of items: `FRKGrid`. A few labelled rows of artwork: `FRKShelves`.
- Asking for text: `FRKKeyboard`. Text as part of a form: `FRKTextField`, or a field inside `FRKDialog`.
- A yes/no question, a message, or a small settings form: `FRKDialog`.
- A number in a range: `FRKSlider`.
- Playing video: `FRKPlayer`.
