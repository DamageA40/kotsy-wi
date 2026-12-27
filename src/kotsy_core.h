#pragma once
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// MPRIS source identifiers (must match rust/kotsy_core/src/mpris.rs).
enum {
    KOTSY_MPRIS_NONE = 0,
    KOTSY_MPRIS_OSU = 1,
    KOTSY_MPRIS_YANDEX = 2,
    KOTSY_MPRIS_YOUTUBE = 3,
    KOTSY_MPRIS_SOUNDCLOUD = 4,
    KOTSY_MPRIS_NAMI = 5,
    KOTSY_MPRIS_BROWSER = 6,
    KOTSY_MPRIS_OTHER = 7,
    KOTSY_MPRIS_SPOTIFY = 8,
};

typedef struct KotsyMprisPlayer {
    const char *bus;
    const char *identity;
    const char *proc_text;
    const char *title;
    const char *url;
    const char *art_url;
    const char *status;
} KotsyMprisPlayer;

typedef struct KotsyMprisChoice {
    int32_t index;
    int32_t source;
} KotsyMprisChoice;

KotsyMprisChoice kotsy_mpris_choose(const KotsyMprisPlayer *players, int32_t count);
char *kotsy_process_text(uint32_t pid, const char *bus);
void kotsy_string_free(char *s);

// Discord local-RPC client (built-in voice mute, StreamKit authorization).
// Must match rust/kotsy_core/src/discord.rs.
enum {
    KOTSY_DISCORD_OK = 0,
    KOTSY_DISCORD_ERR_NO_CLIENT = 1,
    KOTSY_DISCORD_ERR_AUTH = 2,
    KOTSY_DISCORD_ERR_RPC = 3,
    KOTSY_DISCORD_ERR_IO = 4,
    KOTSY_DISCORD_ERR_TIMEOUT = 5,
    KOTSY_DISCORD_ERR_INVALID = 6,
};

int32_t kotsy_discord_get_voice(const char *token, int32_t *out_mute, int32_t *out_deaf, char **out_error);
int32_t kotsy_discord_set_voice(const char *token, int32_t mute, int32_t deaf, int32_t *out_mute, int32_t *out_deaf, char **out_error);
int32_t kotsy_discord_authenticate(const char *token, char **out_error);
int32_t kotsy_discord_authorize(char **out_code, char **out_error);
char *kotsy_discord_load_token(void);
int32_t kotsy_discord_save_token(const char *token);
int32_t kotsy_discord_clear_token(void);
char *kotsy_discord_token_path(void);

// Discord Rich Presence (music). kotsy_discord_presence_set queues a JSON
// activity object for the persistent worker; empty string clears it.
enum {
    KOTSY_PRESENCE_STOPPED = 0,
    KOTSY_PRESENCE_CONNECTING = 1,
    KOTSY_PRESENCE_ACTIVE = 2,
    KOTSY_PRESENCE_ERROR = 3,
};

int32_t kotsy_discord_presence_set(const char *activity_json, char **out_error);
int32_t kotsy_discord_presence_clear(char **out_error);
int32_t kotsy_discord_presence_status(char **out_error);
void kotsy_discord_presence_shutdown(void);

typedef struct KotsyOsuMap {
    char *title;
    char *artist;
    char *version;
    char *creator;
    char *bg_full;
    char *set_id;
    char *beatmap_id;
    char *meta;
    double duration_sec;
    double bpm;
    int32_t mode;
    double cs;
    double ar;
    double od;
    double hp;
} KotsyOsuMap;

bool kotsy_osu_parse_file(const char *path, KotsyOsuMap *out);
void kotsy_osu_map_free(KotsyOsuMap *map);

bool kotsy_osu_parse_window_title(const char *window_title, char **out_title, char **out_diff);

#ifdef __cplusplus
}
#endif
