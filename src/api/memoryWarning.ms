import { Listeners } from "./subscription";

// Apart from appState.ms, which loads the desktop's window: a host listens here without it.
export const memoryWarnings = new Listeners<string>();
