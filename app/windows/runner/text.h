#ifndef RUNNER_TEXT_H_
#define RUNNER_TEXT_H_

#include <flutter/encodable_value.h>

#include <string>

// UTF-8, as Dart has it, in Windows' own way.
std::wstring Wide(const std::string& text);

// Empty when there is none.
std::string Text(const flutter::EncodableMap& map, const char* key);

#endif  // RUNNER_TEXT_H_
