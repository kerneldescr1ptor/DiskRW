//
//  root.h
//  DiskR/W
//
//  Elevates the current process to uid 0 by patching its kernel credential.
//

#ifndef DR_ROOT_H
#define DR_ROOT_H

#ifdef __cplusplus
extern "C" {
#endif

// Returns 0 on success, negative on failure.
int dr_elevate_to_root(void);

#ifdef __cplusplus
}
#endif

#endif /* DR_ROOT_H */
