import "../../src/platform/windows/library";
import "../../src/platform/macos/library";

test "a desktop bridge library links without the native host, which an Ion-window app never imports" {
	assert true;
}
