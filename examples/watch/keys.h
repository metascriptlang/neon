#ifndef NEON_EXAMPLE_KEYS_H
#define NEON_EXAMPLE_KEYS_H

// What an input method does to the focused input of an iPhone app: a composition replaces the last one, a commit ends it.
void keysCompose(const char *text);
void keysCommit(const char *text);
void keysInsert(const char *text);
void keysPaste(const char *text);
// "text|marked text|start,end" of the focused input, "none" without one.
const char *keysShown(void);
// How far the focused input is scrolled, whether it can be, and the class of the view above its keyboard.
const char *keysPlace(void);

#endif
