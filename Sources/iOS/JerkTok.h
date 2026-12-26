#ifndef JERKTOK_H
#define JERKTOK_H
#ifdef __cplusplus
extern "C" {
#endif

/// Presents JerkTok in the active app scene. Calling again while visible is harmless.
void JerkTokPresent(void);

/// Installs the entry gesture once. Also called automatically by the library.
void JerkTokStart(void);

#ifdef __cplusplus
}
#endif
#endif
