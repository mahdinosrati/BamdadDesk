use hbb_common::{bail, ResultType};
use std::{fs, os::windows::{ffi::OsStrExt, fs::MetadataExt}, path::Path};
use windows::{
    core::PCWSTR,
    Win32::{
        Foundation::{LocalFree, HLOCAL},
        Security::{
            Authorization::{GetNamedSecurityInfoW, SE_FILE_OBJECT},
            GetAce, IsWellKnownSid, ACCESS_ALLOWED_ACE, ACE_HEADER, ACL,
            DACL_SECURITY_INFORMATION, OWNER_SECURITY_INFORMATION, PSECURITY_DESCRIPTOR,
            PSID, WinBuiltinAdministratorsSid, WinLocalSystemSid,
        },
    },
};

struct Descriptor(PSECURITY_DESCRIPTOR);
impl Drop for Descriptor {
    fn drop(&mut self) { unsafe { LocalFree(Some(HLOCAL(self.0.0))); } }
}

fn administrator(sid: PSID) -> bool {
    !sid.0.is_null() && unsafe {
        IsWellKnownSid(sid, WinBuiltinAdministratorsSid).as_bool()
            || IsWellKnownSid(sid, WinLocalSystemSid).as_bool()
    }
}

pub(crate) fn verify_path(path: &Path, private: bool) -> ResultType<()> {
    if fs::symlink_metadata(path)?.file_attributes() & 0x400 != 0 {
        bail!("Management paths must not be reparse points");
    }
    let wide: Vec<u16> = path.as_os_str().encode_wide().chain(Some(0)).collect();
    let mut owner = PSID::default();
    let mut acl: *mut ACL = std::ptr::null_mut();
    let mut descriptor = PSECURITY_DESCRIPTOR::default();
    let result = unsafe {
        GetNamedSecurityInfoW(PCWSTR(wide.as_ptr()), SE_FILE_OBJECT,
            DACL_SECURITY_INFORMATION | OWNER_SECURITY_INFORMATION,
            Some(&mut owner), None, Some(&mut acl), None, &mut descriptor)
    };
    let _guard = Descriptor(descriptor);
    if result.0 != 0 || acl.is_null() || !administrator(owner) {
        bail!("Management files must be owned and protected by Administrators or SYSTEM");
    }
    // File data, append, attributes, delete-child, DELETE, WRITE_DAC, WRITE_OWNER,
    // GENERIC_WRITE and GENERIC_ALL must never be granted to ordinary users.
    const MUTATING_RIGHTS: u32 = 0x2 | 0x4 | 0x10 | 0x40 | 0x100 | 0x10000 | 0x40000 | 0x80000 | 0x40000000 | 0x10000000;
    for index in 0..unsafe { (*acl).AceCount } {
        let mut ace = std::ptr::null_mut();
        unsafe { GetAce(acl, u32::from(index), &mut ace)?; }
        if ace.is_null() { bail!("Invalid management ACL"); }
        let header = unsafe { &*(ace as *const ACE_HEADER) };
        if header.AceType == 1 { continue; }
        if header.AceType != 0 { bail!("Unsupported management ACL entry"); }
        let allowed = unsafe { &*(ace as *const ACCESS_ALLOWED_ACE) };
        let sid = PSID((&allowed.SidStart as *const u32).cast_mut().cast());
        if !administrator(sid) && (private || allowed.Mask & MUTATING_RIGHTS != 0) {
            bail!("Management ACL grants untrusted access");
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    #[test]
    fn ordinary_user_files_are_not_trusted_for_service_enrollment() {
        let file = std::env::temp_dir().join(format!("bamdad-untrusted-{}.json", uuid::Uuid::new_v4()));
        std::fs::write(&file, b"{}").unwrap();
        let result = super::verify_path(&file, true);
        std::fs::remove_file(file).unwrap();
        assert!(result.is_err());
    }
}
