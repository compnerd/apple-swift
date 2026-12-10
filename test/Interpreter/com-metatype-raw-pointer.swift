// RUN: %empty-directory(%t)
// RUN: %target-clang -x c %S/Inputs/ForeignCOM/ForeignCOM.c -c -o %t/ForeignCOM.o
// RUN: %target-build-swift-dylib(%t/%target-library-name(COM)) -Xfrontend -enable-experimental-com-interop -Xfrontend -enable-builtin-module -module-name COM -emit-module-path %t/COM.swiftmodule %S/../Inputs/COM.swift %S/../Inputs/COMManagedObject.swift
// RUN: cp %s %t/main.swift
// RUN: %target-build-swift -Xfrontend -enable-experimental-com-interop -Xfrontend -enable-builtin-module -Xfrontend -sil-verify-all -I %t -I %S/Inputs/ForeignCOM %S/Inputs/ForeignCOM.swift %t/main.swift %t/ForeignCOM.o -L %t -lCOM %target-rpath(%t) -o %t/test
// RUN: %target-codesign %t/test %t/%target-library-name(COM)
// RUN: %target-run %t/test %t/%target-library-name(COM) | %FileCheck %s
// RUN: %target-build-swift -O -Xfrontend -enable-experimental-com-interop -Xfrontend -enable-builtin-module -Xfrontend -sil-verify-all -I %t -I %S/Inputs/ForeignCOM %S/Inputs/ForeignCOM.swift %t/main.swift %t/ForeignCOM.o -L %t -lCOM %target-rpath(%t) -o %t/test-opt
// RUN: %target-codesign %t/test-opt
// RUN: %target-run %t/test-opt %t/%target-library-name(COM) | %FileCheck %s
// REQUIRES: executable_test
// REQUIRES: swift_feature_BuiltinModule

import Builtin
import COM
import ForeignCOM

enum MetatypeBridge<Interface> where Interface.Type: COMInterface {
  @inline(never)
  static func copy(_ value: borrowing Interface) -> () -> UnsafeMutableRawPointer {
    let adds = GetForeignCOMAddRefCalls()
    let releases = GetForeignCOMReleaseCalls()
    let pointer = Builtin.bridgeToRawPointer(value)
    precondition(GetForeignCOMAddRefCalls() == adds)
    precondition(GetForeignCOMReleaseCalls() == releases)
    let copied: Interface = Builtin.bridgeFromRawPointer(pointer)
    precondition(GetForeignCOMAddRefCalls() == adds + 1)
    return { ManagedObject<Interface>.passUnretained(copied) }
  }

  @inline(never)
  static func adopt(_ pointer: UnsafeMutableRawPointer) -> () -> UnsafeMutableRawPointer {
    let adds = GetForeignCOMAddRefCalls()
    let releases = GetForeignCOMReleaseCalls()
    let owned = ManagedObject<Interface>.takeRetainedValue(pointer)
    precondition(GetForeignCOMAddRefCalls() == adds)
    precondition(GetForeignCOMReleaseCalls() == releases)
    return { ManagedObject<Interface>.passUnretained(owned) }
  }
}

@inline(never)
func exerciseCopy() {
  let copied = MetatypeBridge<IExtended>.copy(makeExtended(42))
  precondition(GetForeignCOMReferenceCount() == 1)
  let value: any IExtended = Builtin.bridgeFromRawPointer(copied()._rawValue)
  precondition(value.multiply(2) == 84)
  precondition(GetForeignCOMQueryInterfaceCalls() == 0)
  withExtendedLifetime((copied, value)) {}
}
exerciseCopy()
checkDestruction()
print("metatype copy balanced")
// CHECK: metatype copy balanced

@inline(never)
func exerciseClassCopy() {
  let copied = MetatypeBridge<IProperty>.copy(makeProperty(42))
  precondition(GetForeignCOMReferenceCount() == 1)
  let value: any IProperty = Builtin.bridgeFromRawPointer(copied()._rawValue)
  precondition(value.value == 42)
  precondition(GetForeignCOMQueryInterfaceCalls() == 0)
  withExtendedLifetime((copied, value)) {}
}
exerciseClassCopy()
checkDestruction()
print("metatype class copy balanced")
// CHECK-NEXT: metatype class copy balanced

@inline(never)
func exerciseAdoption(_ classBound: Bool) {
  let object = ForeignCOMObject_Create(42)!
  let captured: () -> UnsafeMutableRawPointer
  if classBound {
    let storage = ForeignCOMObject_GetPropertyStorage(object)!
    captured = MetatypeBridge<IProperty>.adopt(storage.load(as: UnsafeMutableRawPointer.self))
    let value: any IProperty = Builtin.bridgeFromRawPointer(captured()._rawValue)
    precondition(value.value == 42)
  } else {
    let storage = ForeignCOMObject_GetValueStorage(object)!
    captured = MetatypeBridge<IExtended>.adopt(storage.load(as: UnsafeMutableRawPointer.self))
    let value: any IExtended = Builtin.bridgeFromRawPointer(captured()._rawValue)
    precondition(value.multiply(2) == 84)
  }
  precondition(GetForeignCOMReferenceCount() == 1)
  precondition(GetForeignCOMQueryInterfaceCalls() == 0)
  withExtendedLifetime(captured) {}
}
exerciseAdoption(false)
checkDestruction()
exerciseAdoption(true)
checkDestruction()
print("metatype adoption balanced")
// CHECK-NEXT: metatype adoption balanced
