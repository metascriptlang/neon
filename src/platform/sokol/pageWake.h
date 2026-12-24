#ifndef NEON_PAGE_WAKE_H
#define NEON_PAGE_WAKE_H

// Calls neonPageTapped at each event that lets a page start its sound and neonPageHidden as the page hides and shows;
// answers whether the page was tapped before.
int neonWatchPage(void);

#endif
