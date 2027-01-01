class_name CardLine
extends Button
## One card summed up on a line: type icon, mana cost (mana cards only) and name.
## The border colour says the type. Scene: card_line.tscn.
## Use: instantiate, then setup(card_data) (before or after adding it to the tree).

signal clicked(line: CardLine)

const ICONS := {
	CardData.Type.ATTACK: preload("res://assets/1-bit_pixel/Sprites_Cropped/RPG/RPG_Crossed_Swords_Duel_PvP_Combat_Battle_War.png"),
	CardData.Type.SUPPORT: preload("res://assets/1-bit_pixel/Sprites_Cropped/RPG/RPG_Item_Stat_Shield_Defense_Armor.png"),
	CardData.Type.MANA: preload("res://assets/1-bit_pixel/Sprites_Cropped/RPG/RPG_Item_Weapon_Staff_Magic.png"),
}
const BORDER_WIDTH := 4
const BACKGROUND := Color("101010")
const HOVER_BACKGROUND := Color("262626")

@export var attack_color := Color("880015")
@export var support_color := Color("22b14c")
@export var mana_color := Color("3f48cc")
## The card shown. Set it in the inspector to preview a line without any other code.
@export var card: CardData

@onready var type_icon: TextureRect = %TypeIcon
@onready var mana_label: Label = %ManaCost
@onready var name_label: Label = %NameLabel


func _ready() -> void:
	pressed.connect(func() -> void: clicked.emit(self))
	_refresh()


func setup(card_data: CardData) -> void:
	card = card_data
	if is_node_ready():
		_refresh()


func _refresh() -> void:
	if card == null:
		return
	var title := card.display_name if card.display_name != "" else str(card.id)
	type_icon.texture = ICONS[card.card_type]
	mana_label.visible = card.card_type == CardData.Type.MANA
	mana_label.text = str(card.mana_cost)
	name_label.text = title
	tooltip_text = title  # the full name, when the line cuts it
	_apply_border(_get_type_color())


func _get_type_color() -> Color:
	match card.card_type:
		CardData.Type.SUPPORT:
			return support_color
		CardData.Type.MANA:
			return mana_color
	return attack_color


func _apply_border(color: Color) -> void:
	add_theme_stylebox_override("normal", _make_style(color, BACKGROUND))
	add_theme_stylebox_override("hover", _make_style(color, HOVER_BACKGROUND))
	add_theme_stylebox_override("pressed", _make_style(color, HOVER_BACKGROUND))


func _make_style(border: Color, background: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(BORDER_WIDTH)
	return style
