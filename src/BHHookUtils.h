#ifndef BH_HOOK_UTILS_H
#define BH_HOOK_UTILS_H

// BHHookUtils.h - Standard Objective-C method swizzling via method_exchangeImplementations

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

/// Safely swizzle an instance method.
/// If the class does not implement origSel itself, class_addMethod adds it pointing to newImp,
/// then we replace the hook method on the class to call the inherited super implementation.
/// Otherwise, we add a new selector for newImp and exchange implementations.
static inline BOOL BHHookMethod(Class cls, SEL origSel, IMP newImp, IMP *origStore) {
    if (!cls || !origSel || !newImp) return NO;
    Method origMethod = class_getInstanceMethod(cls, origSel);
    if (!origMethod) return NO;

    const char *types = method_getTypeEncoding(origMethod);
    // Try to add origSel directly to cls pointing to newImp.
    // If it succeeds, cls was inheriting origSel from a superclass!
    if (class_addMethod(cls, origSel, newImp, types)) {
        // The original implementation is the inherited one from origMethod
        IMP origIMP = method_getImplementation(origMethod);
        if (origStore) *origStore = origIMP;
        return YES;
    }

    // cls already implements origSel directly, so replace its implementation
    IMP origIMP = method_setImplementation(origMethod, newImp);
    if (origStore) *origStore = origIMP;
    return YES;
}

static inline BOOL BHHookMethodIfTypeEncoding(Class cls, SEL origSel,
                                              const char *expectedTypes,
                                              IMP newImp, IMP *origStore) {
    if (!cls || !origSel || !expectedTypes || !newImp) return NO;
    Method method = class_getInstanceMethod(cls, origSel);
    if (!method) return NO;
    const char *actualTypes = method_getTypeEncoding(method);
    if (!actualTypes || strcmp(actualTypes, expectedTypes) != 0) {
        NSLog(@"[BHPlugin] ABI mismatch for -[%@ %@]: expected %s, found %s",
              NSStringFromClass(cls), NSStringFromSelector(origSel),
              expectedTypes, actualTypes ?: "(null)");
        return NO;
    }
    return BHHookMethod(cls, origSel, newImp, origStore);
}

static inline BOOL BHHookClassMethod(Class cls, SEL origSel, IMP newImp, IMP *origStore) {
    if (!cls || !origSel || !newImp) return NO;
    Class metaCls = object_getClass(cls);
    return BHHookMethod(metaCls, origSel, newImp, origStore);
}

static inline BOOL BHAddMethod(Class cls, SEL sel, IMP imp, const char *types) {
    if (!cls || !sel || !imp) return NO;
    return class_addMethod(cls, sel, imp, types);
}

#endif
