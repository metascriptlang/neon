#ifndef NEON_APPLE_ROLES_H
#define NEON_APPLE_ROLES_H

#import <AppKit/AppKit.h>

// RCTConvert.mm accessibilityRoleFromAriaRole: `role`; a role it lacks falls to the trait table.
static NSAccessibilityRole ariaRole(NSString *role) {
	static NSDictionary<NSString *, NSAccessibilityRole> *map;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		map = @{
			@"alert": NSAccessibilityGroupRole, @"alertdialog": NSAccessibilityGroupRole, @"application": NSAccessibilityGroupRole,
			@"article": NSAccessibilityGroupRole, @"banner": NSAccessibilityGroupRole, @"button": NSAccessibilityButtonRole,
			@"cell": NSAccessibilityCellRole, @"checkbox": NSAccessibilityCheckBoxRole, @"columnheader": NSAccessibilityCellRole,
			@"combobox": NSAccessibilityComboBoxRole, @"complementary": NSAccessibilityGroupRole, @"contentinfo": NSAccessibilityGroupRole,
			@"definition": NSAccessibilityGroupRole, @"dialog": NSAccessibilityGroupRole, @"directory": NSAccessibilityListRole,
			@"document": NSAccessibilityGroupRole, @"feed": NSAccessibilityGroupRole, @"figure": NSAccessibilityGroupRole,
			@"form": NSAccessibilityGroupRole, @"grid": NSAccessibilityTableRole, @"gridcell": NSAccessibilityCellRole,
			@"group": NSAccessibilityGroupRole, @"heading": NSAccessibilityStaticTextRole, @"image": NSAccessibilityImageRole,
			@"img": NSAccessibilityImageRole, @"link": NSAccessibilityLinkRole, @"list": NSAccessibilityListRole,
			@"listbox": NSAccessibilityListRole, @"listitem": NSAccessibilityGroupRole, @"log": NSAccessibilityGroupRole,
			@"main": NSAccessibilityGroupRole, @"marquee": NSAccessibilityGroupRole, @"math": NSAccessibilityGroupRole,
			@"menu": NSAccessibilityMenuRole, @"menubar": NSAccessibilityMenuBarRole, @"menuitem": NSAccessibilityMenuItemRole,
			@"menuitemcheckbox": NSAccessibilityMenuItemRole, @"menuitemradio": NSAccessibilityMenuItemRole,
			@"meter": NSAccessibilityLevelIndicatorRole, @"navigation": NSAccessibilityGroupRole, @"none": NSAccessibilityGroupRole,
			@"note": NSAccessibilityGroupRole, @"option": NSAccessibilityStaticTextRole, @"presentation": NSAccessibilityGroupRole,
			@"progressbar": NSAccessibilityProgressIndicatorRole, @"radio": NSAccessibilityRadioButtonRole,
			@"radiogroup": NSAccessibilityRadioGroupRole, @"region": NSAccessibilityGroupRole, @"row": NSAccessibilityRowRole,
			@"rowheader": NSAccessibilityCellRole, @"scrollbar": NSAccessibilityScrollBarRole, @"search": NSAccessibilityGroupRole,
			@"searchbox": NSAccessibilityTextFieldRole, @"separator": NSAccessibilitySplitterRole, @"slider": NSAccessibilitySliderRole,
			@"spinbutton": NSAccessibilityIncrementorRole, @"status": NSAccessibilityGroupRole, @"switch": NSAccessibilityCheckBoxRole,
			@"tab": NSAccessibilityRadioButtonRole, @"table": NSAccessibilityTableRole, @"tablist": NSAccessibilityTabGroupRole,
			@"tabpanel": NSAccessibilityGroupRole, @"term": NSAccessibilityGroupRole, @"textbox": NSAccessibilityTextFieldRole,
			@"timer": NSAccessibilityGroupRole, @"toolbar": NSAccessibilityToolbarRole, @"tooltip": NSAccessibilityGroupRole,
			@"tree": NSAccessibilityOutlineRole, @"treegrid": NSAccessibilityTableRole, @"treeitem": NSAccessibilityRowRole,
		};
	});
	return map[role];
}

// RCTConvert.mm accessibilityRoleFromTrait: `accessibilityRole`.
static NSAccessibilityRole traitRole(NSString *role) {
	static NSDictionary<NSString *, NSAccessibilityRole> *map;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		map = @{
			@"adjustable": NSAccessibilitySliderRole, @"alert": NSAccessibilityStaticTextRole, @"button": NSAccessibilityButtonRole,
			@"checkbox": NSAccessibilityCheckBoxRole, @"combobox": NSAccessibilityComboBoxRole, @"header": NSAccessibilityStaticTextRole,
			@"image": NSAccessibilityImageRole, @"imagebutton": NSAccessibilityButtonRole, @"keyboardkey": NSAccessibilityButtonRole,
			@"link": NSAccessibilityLinkRole, @"menu": NSAccessibilityMenuRole, @"menubar": NSAccessibilityMenuBarRole,
			@"menuitem": NSAccessibilityMenuItemRole, @"none": NSAccessibilityUnknownRole,
			@"progressbar": NSAccessibilityProgressIndicatorRole, @"radio": NSAccessibilityRadioButtonRole,
			@"radiogroup": NSAccessibilityRadioGroupRole, @"scrollbar": NSAccessibilityScrollBarRole,
			@"search": NSAccessibilityTextFieldRole, @"spinbutton": NSAccessibilityIncrementorRole,
			@"summary": NSAccessibilityStaticTextRole, @"switch": NSAccessibilityCheckBoxRole, @"tab": NSAccessibilityButtonRole,
			@"tablist": NSAccessibilityTabGroupRole, @"text": NSAccessibilityStaticTextRole, @"timer": NSAccessibilityStaticTextRole,
			@"toolbar": NSAccessibilityToolbarRole, @"disclosure": NSAccessibilityDisclosureTriangleRole,
			@"group": NSAccessibilityGroupRole, @"list": NSAccessibilityListRole, @"popupbutton": NSAccessibilityPopUpButtonRole,
			@"menubutton": NSAccessibilityMenuButtonRole, @"table": NSAccessibilityTableRole,
		};
	});
	return map[role] ?: NSAccessibilityUnknownRole;
}

#endif
