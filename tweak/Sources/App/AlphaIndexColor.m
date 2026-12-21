// The alphabet index's letters take the accent colour of the look the app runs in: the redesign's own, or the
// native look's (Spotify's green until one is chosen). Defined in App because only App knows both looks.
// Ported from PwEevee (GPL-3.0).
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/AlphaIndex/AlphaIndex.h"
#import "Native/Appearance/Appearance.h"
#import "Redesigned/Kit/SGRTokens.h"

UIColor *SGAlphaIndexColor(void) {
    if (SGRedesignedUI()) return SGRAccent();
    return SGColorRGB(SGAccentRGB());
}
