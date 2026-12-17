"""Pack cut Gemini art from the project files into App/Resources/Sprites (flat names, size-capped).
Usage: python3 tools/pack_art.py  [SRC=/mnt/project-files/secret-garden/art/sprites]"""
import os, glob, sys
from PIL import Image
SRC = os.environ.get("SRC", "/mnt/project-files/secret-garden/art/sprites")
OUT = os.path.join(os.path.dirname(__file__), "..", "App", "Resources", "Sprites")
UI = {
 "badges_0":"ui_dot","badges_1":"ui_pill_red","badges_2":"ui_check","badges_3":"ui_alert","badges_4":"ui_lock","badges_5":"ui_lock_open",
 "badges_6":"ui_ribbon_pink","badges_7":"ui_ribbon_sale","badges_8":"ui_burst",
 "bars_0":"bar_bg","bars_1":"bar_green","bars_2":"bar_gold","bars_3":"bar_blue","bars_4":"plaque_cream","bars_5":"plaque_brown",
 "bars_6":"toggle_on","bars_7":"toggle_off","bars_8":"slider","bars_9":"pill_counter","bars_10":"btn_close","bars_11":"btn_back",
 "buttons_0":"btn_cream","buttons_1":"btn_wood","buttons_2":"btn_grey","buttons_3":"btn_green","buttons_4":"btn_red","buttons_5":"btn_gold",
 "buttons_6":"btn_blue","buttons_7":"btn_purple","buttons_8":"btn_round_light","buttons_9":"btn_round_blue","buttons_10":"tile_gold","buttons_11":"btn_pink",
 "events_0":"ev_xmas","events_1":"ev_snow","events_2":"ev_valentine","events_3":"ev_spring","events_4":"ev_easter","events_5":"ev_summer",
 "events_6":"ev_beach","events_7":"ev_autumn","events_8":"ev_pumpkin","events_9":"ev_ghost","events_10":"ev_lunar","events_11":"ev_birthday",
 "icons_0":"ic_settings","icons_1":"ic_shop","icons_2":"ic_home","icons_3":"ic_sound","icons_4":"ic_music","icons_5":"ic_info","icons_6":"ic_help",
 "icons_7":"ic_mute","icons_8":"ic_share","icons_9":"ic_mail","icons_10":"ic_daily","icons_11":"ic_leaderboard","icons_12":"ic_tasks",
 "icons_13":"ic_friends","icons_14":"ic_play","icons_15":"ic_video",
 "panels_0":"panel_tall","panels_1":"panel_title","panels_2":"panel_dark","panels_3":"panel_square","panels_4":"panel_bubble","panels_5":"panel_strip",
 "stars_0":"star_gold","stars_3":"star_empty","tutorial_0":"tut_hand","tutorial_2":"tut_arrow",
}
SHOP2 = {"chests_0":"chest_wood","chests_1":"chest_silver","chests_2":"chest_gold","chests_3":"chest_royal",
 "chests_4":"chest_wood_open","chests_5":"chest_silver_open","chests_6":"chest_gold_open","chests_7":"chest_royal_open",
 "daily_tiles_0":"dt_normal","daily_tiles_1":"dt_today","daily_tiles_2":"dt_claimed","daily_tiles_3":"dt_big",
 "labels_0":"label_gold","labels_1":"label_green","labels_2":"label_burst","labels_3":"label_corner","labels_4":"label_timer","labels_5":"label_price",
 "shop_bundle":"shop_bundle","shop_gold_chest":"shop_gold_chest","wheel_0":"wheel","wheel_1":"wheel_pointer","wheel_2":"wheel_button"}
CARDS = {"card_back":"card_back","frame_0":"card_frame_0","frame_1":"card_frame_1","frame_2":"card_frame_2","frame_3":"card_frame_3",
 "pack_0":"pack_0","pack_1":"pack_1","pack_2":"pack_2","pack_3":"pack_3","seed_pack_open":"pack_open"}
DAILY = {"daily_0":"dq_calendar","daily_1":"dq_flame","daily_2":"dq_leaf","daily_3":"dq_trophy"}

def put(src, name, cap):
    if not os.path.exists(src): print("missing", src); return
    im = Image.open(src)
    jpg = src.endswith(".jpg")
    im = im.convert("RGB" if jpg else "RGBA")
    if max(im.size) > cap:
        r = cap / max(im.size); im = im.resize((round(im.width*r), round(im.height*r)), Image.LANCZOS)
    p = os.path.join(OUT, name + (".jpg" if jpg else ".png"))
    if jpg: im.save(p, quality=86)
    else: im.save(p, optimize=True)

os.makedirs(OUT, exist_ok=True)
for k, v in UI.items(): put(f"{SRC}/ui/{k}.png", v, 256)
for f in glob.glob(f"{SRC}/ui/*.png"):
    b = os.path.basename(f)[:-4]
    if b.startswith(("avatar_frame","league_","pass_","win_ribbon")): put(f, b, 384)
put(f"{SRC}/ui/pattern_bg.jpg", "pattern_bg", 512)
for k, v in SHOP2.items(): put(f"{SRC}/shop2/{k}.png", v, 320)
for k, v in CARDS.items(): put(f"{SRC}/cards/{k}.png", v, 320)
for k, v in DAILY.items(): put(f"{SRC}/daily/{k}.png", v, 256)
for i in range(6):
    put(f"{SRC}/shop/coins_{i}.png", f"shop_coins_{i}", 256); put(f"{SRC}/shop/dew_{i}.png", f"shop_dew_{i}", 256)
for f in glob.glob(f"{SRC}/albums/*.png"): put(f, "card_" + os.path.basename(f)[:-4], 320)
for f in glob.glob(f"{SRC}/guests/*.png"): put(f, os.path.basename(f)[:-4], 320)
for f in glob.glob(f"{SRC}/decor/*.png"):
    b = os.path.basename(f)[:-4].replace("decor_", "")
    if "unused" not in b and not b.endswith("_v2"): put(f, "decor_" + b, 512)
for f in glob.glob(f"{SRC}/map/node_*.png"):
    if "unused" not in f: put(f, os.path.basename(f)[:-4], 256)
for f in glob.glob(f"{SRC}/fx/*.png"):
    b = os.path.basename(f)[:-4]
    if "unused" not in b and not b.startswith(("map_", "p_")): put(f, b, 256)
put(f"{SRC}/fx/win_wreath.png", "win_wreath", 512)
for f in glob.glob(f"{SRC}/events/*.jpg"): put(f, os.path.basename(f)[:-4], 1024)
for n in ["mystery_seed_closed","mystery_seed_cracked","mystery_seed_open","rarity_common","rarity_uncommon","rarity_rare","rarity_epic","rarity_legendary",
          "streak_flame_1","streak_flame_2","streak_flame_3","streak_flame_4"]:
    put(f"{SRC}/v1ideas/{n}.png", n, 320)
put(f"{SRC}/v1ideas/race_track.jpg", "race_track", 1280)
print(len(os.listdir(OUT)), "files")
