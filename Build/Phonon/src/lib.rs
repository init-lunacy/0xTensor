//! Local-only Phonon. One serial Swift owner per handle, one active clause.
//! No audio queues here: the upstream iterator already bounds work in flight.
use ptts::checkpoint::{Checkpoint, ResolveOptions};
use ptts::preprocess::Lang;
use ptts::synth::{DeviceKind, Quant, SpeechOptions, SpeechStream, Synth};
use ptts::wav::Sample;
use std::ffi::{CStr, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::Once;

pub struct Voice {
    model: Synth,
    stream: Option<SpeechStream>,
    frame: Vec<i16>,
}

// Safety for the exported functions: C strings are non-null, NUL terminated,
// handles are live and exclusively held, and output pointers are writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tensor_voice_load(path: *const c_char) -> *mut Voice {
    catch_unwind(|| {
        static INIT: Once = Once::new();
        INIT.call_once(|| xn::set_num_threads(1));
        let path = unsafe { CStr::from_ptr(path) }.to_str().ok()?;
        if !std::path::Path::new(path).is_absolute() {
            return None;
        }
        let checkpoint = Checkpoint::locate(
            path,
            ResolveOptions {
                quant: Quant::F32,
                weights: None,
            },
        )
        .ok()?;
        let mut model = checkpoint
            .builder(Lang::En)
            .device(DeviceKind::Cpu)
            .temperature(0.)
            .seed(42)
            .build()
            .ok()?;
        checkpoint.register_voices(&mut model);
        Some(Box::into_raw(Box::new(Voice {
            model,
            stream: None,
            frame: Vec::new(),
        })))
    })
    .ok()
    .flatten()
    .unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tensor_voice_start(voice: *mut Voice, text: *const c_char) -> bool {
    catch_unwind(AssertUnwindSafe(|| {
        let v = unsafe { &mut *voice };
        let text = unsafe { CStr::from_ptr(text) }.to_str().ok()?;
        if v.stream.is_some() || text.is_empty() || text.len() > 2048 {
            return None;
        }
        let stream = v
            .model
            .stream_with(text, &SpeechOptions::default().seed(42))
            .ok()?;
        if stream.sample_rate() != 24000 {
            return None;
        }
        v.stream = Some(stream);
        Some(())
    }))
    .ok()
    .flatten()
    .is_some()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tensor_voice_next(voice: *mut Voice, data: *mut *const i16) -> i32 {
    catch_unwind(AssertUnwindSafe(|| {
        let v = unsafe { &mut *voice };
        let Some(stream) = &mut v.stream else {
            return -1;
        };
        for result in stream {
            let Ok(frame) = result else { return -1 };
            if frame.is_empty() {
                continue;
            }
            if frame.len() > 24000 * 24 || !frame.iter().all(|x| x.is_finite()) {
                return -1;
            }
            v.frame.clear();
            v.frame.extend(frame.iter().map(Sample::to_i16));
            unsafe { *data = v.frame.as_ptr() };
            return v.frame.len() as i32;
        }
        0
    }))
    .unwrap_or(-1)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tensor_voice_stop(voice: *mut Voice) {
    let _ = catch_unwind(AssertUnwindSafe(|| unsafe { (*voice).stream = None }));
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tensor_voice_free(voice: *mut Voice) {
    let _ = catch_unwind(AssertUnwindSafe(|| unsafe { drop(Box::from_raw(voice)) }));
}
