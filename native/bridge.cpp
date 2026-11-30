// This adapter links the Spine Runtimes. See vendor/LICENSE for their terms.
#include <spine/spine.h>
#include <spine/SkeletonRenderer.h>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <memory>

namespace spine {
SpineExtension *getDefaultExtension() { return new DefaultSpineExtension(); }
}
using namespace spine;

namespace {
struct Loader : TextureLoader {
    void load(AtlasPage &page, const String &) override { page.texture = reinterpret_cast<void *>(static_cast<intptr_t>(page.index + 1)); }
    void unload(void *) override {}
};
struct Asset {
    int references = 1;
    Loader loader;
    std::unique_ptr<Atlas> atlas;
    std::unique_ptr<SkeletonData> data;
};
struct EventCopy {
    std::string name, text;
    float time, value;
    int integer;
};
struct Instance : AnimationStateListenerObject {
    Asset *asset;
    Skeleton skeleton;
    AnimationStateData stateData;
    AnimationState state;
    SkeletonRenderer renderer;
    std::vector<EventCopy> events;
    Instance(Asset *a) : asset(a), skeleton(a->data.get()), stateData(a->data.get()), state(&stateData) {
        state.setListener(this);
        skeleton.updateWorldTransform(Physics_Reset);
    }
    ~Instance() { state.setListener(static_cast<AnimationStateListenerObject *>(nullptr)); }
    void callback(AnimationState *, EventType type, TrackEntry *, Event *event) override {
        if (type == EventType_Event && event) {
            const char *text = event->getStringValue().buffer();
            events.push_back({event->getData().getName().buffer(), text ? text : "",
                event->getTime(), event->getFloatValue(), event->getIntValue()});
        }
    }
};
}

extern "C" {
static void *load_asset(const unsigned char *data, int length, bool binary, const char *atlas, char *error, int capacity) {
    std::unique_ptr<Asset> a(new Asset());
    a->atlas.reset(new Atlas(atlas, static_cast<int>(strlen(atlas)), "", &a->loader));
    if (!a->atlas->getPages().size() || !a->atlas->getRegions().size()) {
        snprintf(error, capacity, "Atlas must contain pages and regions"); return nullptr;
    }
    auto &regions = a->atlas->getRegions();
    for (size_t i = 0; i < regions.size(); ++i) regions[i]->rendererObject = regions[i]->page->texture;
    if (binary) {
        SkeletonBinary reader(a->atlas.get());
        a->data.reset(reader.readSkeletonData(data, length));
        if (!a->data) { snprintf(error, capacity, "%s", reader.getError().buffer()); return nullptr; }
    } else {
        SkeletonJson reader(a->atlas.get());
        a->data.reset(reader.readSkeletonData(reinterpret_cast<const char *>(data)));
        if (!a->data) { snprintf(error, capacity, "%s", reader.getError().buffer()); return nullptr; }
    }
    return a.release();
}
void *gs_asset_new(const char *json, const char *atlas, char *error, int capacity) {
    return load_asset(reinterpret_cast<const unsigned char *>(json), static_cast<int>(strlen(json)), false, atlas, error, capacity);
}
void *gs_asset_new_binary(const unsigned char *data, int length, const char *atlas, char *error, int capacity) {
    return load_asset(data, length, true, atlas, error, capacity);
}
int gs_animation_count(Asset *a) { return static_cast<int>(a->data->getAnimations().size()); }
const char *gs_animation_name(Asset *a, int n) { return a->data->getAnimations()[n]->getName().buffer(); }
float gs_animation_duration(Asset *a, int n) { return a->data->getAnimations()[n]->getDuration(); }
int gs_skin_count(Asset *a) { return static_cast<int>(a->data->getSkins().size()); }
const char *gs_skin_name(Asset *a, int n) { return a->data->getSkins()[n]->getName().buffer(); }
void gs_asset_free(Asset *a) { if (--a->references == 0) delete a; }
int gs_page_count(Asset *a) { return static_cast<int>(a->atlas->getPages().size()); }
const char *gs_page_name(Asset *a, int i) { return a->atlas->getPages()[i]->name.buffer(); }
int gs_page_width(Asset *a, int i) { return a->atlas->getPages()[i]->width; }
int gs_page_height(Asset *a, int i) { return a->atlas->getPages()[i]->height; }
bool gs_page_pma(Asset *a, int i) { return a->atlas->getPages()[i]->pma; }
int gs_page_filter(Asset *a, int i) {
    auto *p = a->atlas->getPages()[i];
    if (p->uWrap != TextureWrap_ClampToEdge || p->vWrap != TextureWrap_ClampToEdge) return -1;
    if (p->minFilter == TextureFilter_Nearest && p->magFilter == TextureFilter_Nearest) return 0;
    if (p->minFilter == TextureFilter_Linear && p->magFilter == TextureFilter_Linear) return 1;
    return -1;
}
void *gs_instance_new(Asset *a) { auto *i = new Instance(a); ++a->references; return i; }
void gs_instance_free(Instance *i) { auto *a = i->asset; delete i; gs_asset_free(a); }
bool gs_play(Instance *i, const char *name, int track, bool loop, bool queue, float delay) {
    Animation *animation = i->asset->data->findAnimation(name);
    if (!animation) return false;
    if (queue) i->state.addAnimation(track, animation, loop, delay);
    else i->state.setAnimation(track, animation, loop);
    return true;
}
bool gs_mix(Instance *i, const char *from, const char *to, float seconds) {
    auto *a = i->asset->data->findAnimation(from), *b = i->asset->data->findAnimation(to);
    if (!a || !b) return false;
    i->stateData.setMix(a, b, seconds); return true;
}
void gs_clear(Instance *i) { i->state.clearTracks(); i->skeleton.setToSetupPose(); i->skeleton.updateWorldTransform(Physics_Reset); }
bool gs_skin(Instance *i, const char *name) {
    Skin *skin = i->asset->data->findSkin(name);
    if (!skin) return false;
    i->skeleton.setSkin(skin); i->skeleton.setSlotsToSetupPose(); return true;
}
bool gs_attachment(Instance *i, const char *slotName, const char *name) {
    Slot *slot = i->skeleton.findSlot(slotName);
    if (!slot) return false;
    Attachment *attachment = name ? i->skeleton.getAttachment(slotName, name) : nullptr;
    if (name && !attachment) return false;
    slot->setAttachment(attachment); return true;
}
bool gs_bone_local(Instance *i, const char *name, float *values, bool write) {
    Bone *bone = i->skeleton.findBone(name);
    if (!bone) return false;
    if (write) {
        bone->setX(values[0]); bone->setY(values[1]); bone->setRotation(values[2]);
        bone->setScaleX(values[3]); bone->setScaleY(values[4]); bone->setShearX(values[5]); bone->setShearY(values[6]);
    } else {
        values[0]=bone->getX(); values[1]=bone->getY(); values[2]=bone->getRotation();
        values[3]=bone->getScaleX(); values[4]=bone->getScaleY(); values[5]=bone->getShearX(); values[6]=bone->getShearY();
    }
    return true;
}
void gs_advance(Instance *i, float delta) {
    i->events.clear(); i->state.update(delta); i->state.apply(i->skeleton); i->skeleton.update(delta);
}
/* Moves the current entry on a track to `seconds` without reporting timeline events. */
bool gs_seek(Instance *i, int track, float seconds) {
    TrackEntry *entry = i->state.getCurrent(track);
    if (!entry) return false;
    entry->setTrackTime(seconds);
    i->state.apply(i->skeleton);
    i->events.clear();
    return true;
}
/* Returns the current entry's track time, or -1 when the track is empty. */
float gs_track_time(Instance *i, int track) {
    TrackEntry *entry = i->state.getCurrent(track);
    return entry ? entry->getTrackTime() : -1.0f;
}
void gs_evaluate(Instance *i, bool advancePhysics) { i->skeleton.updateWorldTransform(advancePhysics ? Physics_Update : Physics_Pose); }
void *gs_render(Instance *i) { return i->renderer.render(i->skeleton); }
void *gs_next(RenderCommand *c) { return c->next; }
float *gs_positions(RenderCommand *c) { return c->positions; }
float *gs_uvs(RenderCommand *c) { return c->uvs; }
uint16_t *gs_indices(RenderCommand *c) { return c->indices; }
uint32_t *gs_colors(RenderCommand *c) { return c->colors; }
uint32_t *gs_dark_colors(RenderCommand *c) { return c->darkColors; }
int gs_vertices(RenderCommand *c) { return c->numVertices; }
int gs_index_count(RenderCommand *c) { return c->numIndices; }
int gs_blend(RenderCommand *c) { return c->blendMode; }
int gs_page(RenderCommand *c) { return static_cast<int>(reinterpret_cast<intptr_t>(c->texture)) - 1; }
int gs_bone_count(Instance *i) { return static_cast<int>(i->skeleton.getBones().size()); }
const char *gs_bone_name(Instance *i, int n) { return i->skeleton.getBones()[n]->getData().getName().buffer(); }
void gs_bone_matrix(Instance *i, int n, float *m) {
    Bone *b = i->skeleton.getBones()[n];
    m[0]=b->getA(); m[1]=b->getB(); m[2]=b->getC(); m[3]=b->getD(); m[4]=b->getWorldX(); m[5]=b->getWorldY();
}
int gs_slot_count(Instance *i) { return static_cast<int>(i->skeleton.getSlots().size()); }
const char *gs_slot_name(Instance *i, int n) { return i->skeleton.getSlots()[n]->getData().getName().buffer(); }
const char *gs_slot_bone(Instance *i, int n) { return i->skeleton.getSlots()[n]->getBone().getData().getName().buffer(); }
int gs_event_count(Instance *i) { return static_cast<int>(i->events.size()); }
const char *gs_event_name(Instance *i, int n) { return i->events[n].name.c_str(); }
const char *gs_event_text(Instance *i, int n) { return i->events[n].text.c_str(); }
int gs_event_int(Instance *i, int n) { return i->events[n].integer; }
float gs_event_float(Instance *i, int n) { return i->events[n].value; }
float gs_event_time(Instance *i, int n) { return i->events[n].time; }
}
