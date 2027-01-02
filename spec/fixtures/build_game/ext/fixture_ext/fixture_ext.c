#include <ruby.h>

static VALUE fixture_ext_message(VALUE self) {
    return rb_str_new_cstr("native-extension-ok");
}

void Init_fixture_ext(void) {
    VALUE mod = rb_define_module("FixtureExt");
    rb_define_singleton_method(mod, "message", fixture_ext_message, 0);
}
