when (raiser) {
	export { Scene2D, Label, Scene2DProps, LabelProps } from "../platform/raiser/scene2d";
} else {
	export {
		Scene2D, Group, TileGroup, Rect, Sprite, Icon, Anim, ScaleGrid, Underline, Selection, Graphics, Mask, Label,
	} from "./scene2d/scene2d";
}
