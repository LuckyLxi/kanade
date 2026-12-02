#ifndef RUNNER_SOFTWARE_RENDERING_H_
#define RUNNER_SOFTWARE_RENDERING_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

// Wraps ANGLE's D3D11 device creation. Applies the "disable hardware
// acceleration" setting, read once before the engine is created (a change
// applies on the next launch), and turns on D3D11 multithread protection.
void HookAngleDevice();

// kanade/rendering: "get" returns the saved setting, "set" saves a bool.
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateSoftwareRenderingChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_SOFTWARE_RENDERING_H_
