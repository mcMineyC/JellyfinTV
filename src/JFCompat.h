// Transitional shim: the generic UI toolkit moved to FRKit (now the FRKit/ submodule) and its names changed
// from JF* / jf* to FRK* / frk*. This header maps the old names onto the new ones so the screens
// that were not touched by the refactor (Home, Detail, Player, Music, ...) still compile.
//
// It is mechanical to remove: run tools/migrate-names.sh (see docs/frkit-migration.md),
// then delete this file and the #import in JF.h.

#import "FRKit.h"

// types
typedef FRKKey JFKey;
typedef FRKTileStyle JFTileStyle;
typedef FRKPinMode JFPinMode;

#define JFKeyNone FRKKeyNone
#define JFKeyUp FRKKeyUp
#define JFKeyDown FRKKeyDown
#define JFKeyLeft FRKKeyLeft
#define JFKeyRight FRKKeyRight
#define JFKeySelect FRKKeySelect
#define JFKeyMenu FRKKeyMenu
#define JFKeyPlayPause FRKKeyPlayPause
#define JFKeySelectHold FRKKeySelectHold
#define JFKeyFwd FRKKeyFwd
#define JFKeyRew FRKKeyRew
#define JFTilePoster FRKTilePoster
#define JFTileThumb FRKTileThumb
#define JFTileSquare FRKTileSquare
#define JFTileAction FRKTileAction
#define JFPinVerify FRKPinVerify
#define JFPinNew FRKPinNew

// classes
#define JFScreen FRKScreen
#define JFRows FRKRows
#define JFMenu FRKMenu
#define JFMenuItem FRKMenuItem
#define JFKeyboard FRKKeyboard
#define JFImages FRKImages
#define JFPinPad FRKPinPad

// functions and colours
#define JFLog FRKLog
#define JFRuntimeReady FRKRuntimeReady
#define JFBundle FRKBundle
#define JFScreenSize FRKScreenSize
#define JFP FRKP
#define JFFont FRKFont
#define JFBoldFont FRKBoldFont
#define JFLightFont FRKLightFont
#define JFRGB FRKRGB
#define JFLabel FRKLabel
#define JFToastNext FRKToastNext
#define JFColorBG FRKColorBG
#define JFColorCard FRKColorCard
#define JFColorAccent FRKColorAccent
#define JFColorText FRKColorText
#define JFColorDim FRKColorDim

// members (selectors and properties; macros substitute inside selector names too)
#define jfRoot frkRoot
#define jfBuild frkBuild
#define jfAppear frkAppear
#define jfDisappear frkDisappear
#define jfKey frkKey
#define jfKeyUp frkKeyUp
#define jfText frkText
#define jfWantsRepeat frkWantsRepeat
#define jfPush frkPush
#define jfPop frkPop
#define jfBusy frkBusy
#define jfNotice frkNotice
#define jfToast frkToast
#define jfAlive frkAlive
#define jfFooter frkFooter
#define setJfFooter setFrkFooter
#define jfFocus frkFocus
#define setJfFocus setFrkFocus
#define jfItemsBlock frkItemsBlock
#define setJfItemsBlock setFrkItemsBlock
#define jfReload frkReload
#define jfIndex frkIndex
#define setJfIndex setFrkIndex
#define jfSetTitles frkSetTitles
#define jfMove frkMove
#define jfCount frkCount
#define jfLit frkLit
#define setJfLit setFrkLit
