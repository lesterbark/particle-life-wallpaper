// Particle Life physics in C, for the Mac version. The same rules, numbers and names as src/sim.asm,
// so the tests in tests/ run on both.
#pragma once
#include <stdint.h>
#ifdef _WIN32
#define API __declspec(dllexport)
#else
#define API __attribute__((visibility("default")))
#endif
typedef struct { float x, y, crowd; uint32_t kind; } SimParticle;     // kind: species | size << 8

// the values behind settings.ini. Call sim_apply after changing any of them
extern API int s_count, s_types;
extern API float s_radius, s_rep, s_attr, s_damp, s_dt, c_lim, c_soft, c_mutual, c_chase, c_self0, c_self1, c_walk;
extern API int use_custom, npart, mouse_on;
extern API uint64_t rng_state;

API void sim_apply(void);
API void sim_init(int w, int h);                // place particles; rules are made on the first call only
API void sim_scatter(void);                     // every particle to a random place; keeps the rules
API void sim_new_rules(void);
API void sim_walk(void);                        // nudge the rules by a small random step
API void sim_shape_rules(void);                 // work out the goal from the random or custom rules
API void sim_snap_rules(void);                  // use the goal at once, without blending
API void sim_step(void);
API void sim_export(void *out, float back);     // SimParticle for each one. back: 1..0 of the last step still to come
API void sim_mouse(int on, float x, float y, float vx, float vy, const float *par);
API float *sim_goal(void);                      // 8 x 8, [who][toward whom], -50 attracts, 50 repels
API float *sim_custom(void);
