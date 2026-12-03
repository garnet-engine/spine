{% if flag?(:darwin) %}
  @[Link(ldflags: "#{__DIR__}/../../native/libgarnet-spine.a")]
  @[Link("c++")]
{% elsif flag?(:win32) %}
  @[Link(ldflags: "#{__DIR__}/../../native/garnet-spine.lib")]
{% else %}
  @[Link(ldflags: "#{__DIR__}/../../native/libgarnet-spine.a -lstdc++")]
{% end %}
lib GarnetSpine
  fun asset_new = gs_asset_new(json : UInt8*, atlas : UInt8*, error : UInt8*, capacity : Int32) : Void*
  fun asset_new_binary = gs_asset_new_binary(data : UInt8*, length : Int32, atlas : UInt8*, error : UInt8*, capacity : Int32) : Void*
  fun animation_count = gs_animation_count(asset : Void*) : Int32
  fun animation_name = gs_animation_name(asset : Void*, index : Int32) : UInt8*
  fun animation_duration = gs_animation_duration(asset : Void*, index : Int32) : Float32
  fun skin_count = gs_skin_count(asset : Void*) : Int32
  fun skin_name = gs_skin_name(asset : Void*, index : Int32) : UInt8*
  fun asset_free = gs_asset_free(asset : Void*)
  fun page_count = gs_page_count(asset : Void*) : Int32
  fun page_name = gs_page_name(asset : Void*, index : Int32) : UInt8*
  fun page_width = gs_page_width(asset : Void*, index : Int32) : Int32
  fun page_height = gs_page_height(asset : Void*, index : Int32) : Int32
  fun page_pma = gs_page_pma(asset : Void*, index : Int32) : Bool
  fun page_filter = gs_page_filter(asset : Void*, index : Int32) : Int32
  fun instance_new = gs_instance_new(asset : Void*) : Void*
  fun instance_free = gs_instance_free(instance : Void*)
  fun play = gs_play(instance : Void*, name : UInt8*, track : Int32, loop : Bool, queue : Bool, delay : Float32) : Bool
  fun mix = gs_mix(instance : Void*, from : UInt8*, to : UInt8*, seconds : Float32) : Bool
  fun clear = gs_clear(instance : Void*)
  fun advance = gs_advance(instance : Void*, delta : Float32)
  fun seek = gs_seek(instance : Void*, track : Int32, seconds : Float32) : Bool
  fun track_time = gs_track_time(instance : Void*, track : Int32) : Float32
  fun evaluate = gs_evaluate(instance : Void*, advance_physics : Bool)
  fun skin = gs_skin(instance : Void*, name : UInt8*) : Bool
  fun attachment = gs_attachment(instance : Void*, slot : UInt8*, name : UInt8*) : Bool
  fun bone_local = gs_bone_local(instance : Void*, name : UInt8*, values : Float32*, write : Bool) : Bool
  fun render = gs_render(instance : Void*) : Void*
  fun next_command = gs_next(command : Void*) : Void*
  fun positions = gs_positions(command : Void*) : Float32*
  fun uvs = gs_uvs(command : Void*) : Float32*
  fun indices = gs_indices(command : Void*) : UInt16*
  fun colors = gs_colors(command : Void*) : UInt32*
  fun dark_colors = gs_dark_colors(command : Void*) : UInt32*
  fun vertices = gs_vertices(command : Void*) : Int32
  fun index_count = gs_index_count(command : Void*) : Int32
  fun blend = gs_blend(command : Void*) : Int32
  fun page = gs_page(command : Void*) : Int32
  fun bone_count = gs_bone_count(instance : Void*) : Int32
  fun bone_name = gs_bone_name(instance : Void*, index : Int32) : UInt8*
  fun bone_matrix = gs_bone_matrix(instance : Void*, index : Int32, matrix : Float32*)
  fun slot_count = gs_slot_count(instance : Void*) : Int32
  fun slot_name = gs_slot_name(instance : Void*, index : Int32) : UInt8*
  fun slot_bone = gs_slot_bone(instance : Void*, index : Int32) : UInt8*
  fun event_count = gs_event_count(instance : Void*) : Int32
  fun event_name = gs_event_name(instance : Void*, index : Int32) : UInt8*
  fun event_text = gs_event_text(instance : Void*, index : Int32) : UInt8*
  fun event_int = gs_event_int(instance : Void*, index : Int32) : Int32
  fun event_float = gs_event_float(instance : Void*, index : Int32) : Float32
  fun event_time = gs_event_time(instance : Void*, index : Int32) : Float32
end
