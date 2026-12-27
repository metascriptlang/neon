extern function uiSoundsLoading(): int32 from "ui.soundsLoading";

// The effects a guest has asked for whose files are still loading, for a host that waits for their lengths before it moves
// a held clock; a picture does not wait for them, so `imagesLoading` leaves them out.
export function soundsLoading(): int32 { return uiSoundsLoading(); }
