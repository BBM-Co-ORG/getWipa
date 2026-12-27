// Empty translation unit so SwiftPM compiles CWipaCore as a standard C target
// exporting wipa_core.h for static linking against libwipa_core_ffi.a.
int wipa_c_bridge_anchor(void) { return 0; }
