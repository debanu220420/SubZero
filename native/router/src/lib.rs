use serde::{Deserialize, Serialize};
use std::ffi::{c_char, CStr, CString};

#[derive(Debug, Deserialize, Serialize, Clone, PartialEq)]
pub struct Candidate {
    pub id: String,
    pub enabled: bool,
    pub cooling: bool,
    pub in_flight: u32,
    pub priority: i32,
    pub last_used: u64,
    pub failures: u32,
}
#[derive(Debug, Deserialize)]
struct Request {
    strategy: String,
    candidates: Vec<Candidate>,
}

pub fn rank(strategy: &str, candidates: Vec<Candidate>) -> Vec<String> {
    let mut eligible: Vec<_> = candidates
        .into_iter()
        .filter(|c| c.enabled && !c.cooling)
        .collect();
    eligible.sort_by(|a, b| {
        let order = match strategy {
            "round_robin" => a.last_used.cmp(&b.last_used),
            "least_busy" => a.in_flight.cmp(&b.in_flight).then(a.last_used.cmp(&b.last_used)),
            "smart" => a.failures.cmp(&b.failures).then(a.in_flight.cmp(&b.in_flight))
                .then(a.priority.cmp(&b.priority)).then(a.last_used.cmp(&b.last_used)),
            _ => a.priority.cmp(&b.priority).then(a.last_used.cmp(&b.last_used)),
        };
        order.then(a.id.cmp(&b.id))
    });
    eligible.into_iter().map(|c| c.id).collect()
}

/// Caller owns the returned UTF-8 string and must call flux_free.
/// Input must be valid NUL-terminated UTF-8; never pass a secret.
#[no_mangle]
pub unsafe extern "C" fn flux_rank(input: *const c_char) -> *mut c_char {
    if input.is_null() { return std::ptr::null_mut(); }
    let result = CStr::from_ptr(input).to_str().ok()
        .and_then(|s| serde_json::from_str::<Request>(s).ok())
        .and_then(|r| serde_json::to_string(&rank(&r.strategy, r.candidates)).ok());
    match result.and_then(|s| CString::new(s).ok()) {
        Some(s) => s.into_raw(),
        None => std::ptr::null_mut(),
    }
}

/// Only release pointers returned by flux_rank, exactly once.
#[no_mangle]
pub unsafe extern "C" fn flux_free(ptr: *mut c_char) {
    if !ptr.is_null() { drop(CString::from_raw(ptr)); }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn c(id: &str, priority: i32, last_used: u64) -> Candidate {
        Candidate { id: id.into(), enabled: true, cooling: false, in_flight: 0,
            priority, last_used, failures: 0 }
    }
    #[test]
    fn rejects_disabled_and_cooling() {
        let mut a = c("a", 0, 0); a.enabled = false;
        let mut b = c("b", 0, 0); b.cooling = true;
        assert_eq!(rank("smart", vec![a,b,c("c",1,0)]), vec!["c"]);
    }
    #[test]
    fn deterministic_priority() {
        assert_eq!(rank("priority", vec![c("c",1,2),c("b",0,3),c("a",0,3)]), vec!["a","b","c"]);
    }
    #[test]
    fn rotates_least_recently_used() {
        assert_eq!(rank("round_robin",vec![c("a",0,10),c("b",5,0)]),vec!["b","a"]);
    }
    #[test]
    fn smart_avoids_failed_key() {
        let mut a = c("a",0,0); a.failures = 2;
        assert_eq!(rank("smart",vec![a,c("b",9,1)]),vec!["b","a"]);
    }
    #[test]
    fn least_busy() {
        let mut a = c("a",0,1); a.in_flight = 1;
        assert_eq!(rank("least_busy",vec![a,c("b",1,2)]), vec!["b","a"]);
    }
}
