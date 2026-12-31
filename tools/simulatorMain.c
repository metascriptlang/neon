extern void MsMain(void);
extern int cmdCount;
extern char **cmdLine;
extern char **gEnv;
extern int msProgramResult;

// The entry Ion's generated iOS project has (ion/tooling/generator/xcode.ms iosEntry), for a build without Xcode.
int main(int argc, char **argv, char **env) {
	cmdCount = argc;
	cmdLine = argv;
	gEnv = env;
	MsMain();
	return msProgramResult;
}
