#include <fbjni/fbjni.h>
#include <jni.h>

#include "PhotoCropOnLoad.hpp"

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void*) {
  return facebook::jni::initialize(vm, [] { margelo::nitro::photocrop::registerAllNatives(); });
}
