package cnc_app

import "core:c"
import "core:os"
import CT "core:sys/darwin/CoreText"
import Sec "core:sys/darwin/Security"
import CF "core:sys/darwin/CoreFoundation"
import "core:strings"

foreign import sqlite "system:sqlite3"
@(private)
foreign sqlite {
	sqlite3_open :: proc(path: cstring, db: ^rawptr) -> i32 ---
	sqlite3_close :: proc(db: rawptr) -> i32 ---
	sqlite3_prepare_v2 :: proc(db: rawptr, sql: cstring, n: i32, stmt: ^rawptr, tail: rawptr) -> i32 ---
	sqlite3_bind_blob :: proc(stmt: rawptr, i: i32, p: rawptr, n: i32, free: rawptr) -> i32 ---
	sqlite3_step :: proc(stmt: rawptr) -> i32 ---
	sqlite3_finalize :: proc(stmt: rawptr) -> i32 ---
	sqlite3_column_blob :: proc(stmt: rawptr, column: i32) -> rawptr ---
	sqlite3_column_bytes :: proc(stmt: rawptr, column: i32) -> i32 ---
}

Local_Store :: struct { db: rawptr }

store_open :: proc(path: cstring) -> (store: Local_Store, ok: bool) {
	if sqlite3_open(path,&store.db) == 0 {
		stmt: rawptr
		if sqlite3_prepare_v2(store.db,"CREATE TABLE IF NOT EXISTS cnc_cache(k BLOB PRIMARY KEY,v BLOB)",-1,&stmt,nil) == 0 {
			ok = sqlite3_step(stmt) == 101
			_ = sqlite3_finalize(stmt)
		}
	}
	if !ok { store_close(&store) }
	return
}

store_close :: proc(store: ^Local_Store) {
	if store.db != nil { _ = sqlite3_close(store.db); store.db = nil }
}

@(private)
store_query :: proc(store: Local_Store, key: string, value: Maybe(string)) -> (result: string, ok: bool) {
	if store.db == nil || key == "" || len(key)>int(max(i32)) { return }
	stmt: rawptr
	sql: cstring = "SELECT v FROM cnc_cache WHERE k=?"
	if value != nil { sql = "INSERT OR REPLACE INTO cnc_cache(k,v) VALUES(?,?)" }
	if sqlite3_prepare_v2(store.db,sql,-1,&stmt,nil) != 0 { return }
	defer sqlite3_finalize(stmt)
	if sqlite3_bind_blob(stmt,1,raw_data(key),i32(len(key)),nil) != 0 { return }
	if data,write := value.?; write {
		if len(data)>int(max(i32)) || sqlite3_bind_blob(stmt,2,raw_data(data),i32(len(data)),nil)!=0 { return }
		return "", sqlite3_step(stmt)==101
	}
	if sqlite3_step(stmt)!=100 { return }
	p := cast([^]byte)sqlite3_column_blob(stmt,0)
	n := sqlite3_column_bytes(stmt,0)
	if n==0 { return "",true }
	return strings.clone(string(p[:n])),true
}

store_put :: proc(store: Local_Store, key,value: string) -> bool {
	_,ok := store_query(store,key,value)
	return ok
}

store_get :: proc(store: Local_Store, key: string) -> (string,bool) {
	return store_query(store,key,nil)
}

Keychain_Action :: enum { Read, Write, Remove }

// Use an app-specific service and account. The caller owns a successful read.
keychain :: proc(action: Keychain_Action, service,account: string, secret := "") -> (value: string, status: i32) {
	if service=="" || account=="" || max(len(service),len(account),len(secret))>int(max(u32)) { return "",-50 }
	item: Sec.SecKeychainItemRef
	data: rawptr
	svc,acct := strings.clone_to_cstring(service),strings.clone_to_cstring(account)
	defer delete(svc)
	defer delete(acct)
	size: u32
	ns,na := u32(len(service)),u32(len(account))
	status = Sec.SecKeychainFindGenericPassword(nil,ns,svc,na,acct,
		&size if action==.Read else nil,&data if action==.Read else nil,&item)
	defer if item!=nil { CF.Release(item) }
	defer if data!=nil { _ = Sec.SecKeychainItemFreeContent(nil,data) }
	if action==.Write && status == -25300 {
		return "",Sec.SecKeychainAddGenericPassword(nil,ns,svc,na,acct,u32(len(secret)),raw_data(secret),nil)
	}
	if status!=0 { return }
	switch action {
	case .Read: if size>0 { value=strings.clone(string((cast([^]byte)data)[:size])) }
	case .Write: status=Sec.SecKeychainItemModifyAttributesAndData(item,nil,u32(len(secret)),raw_data(secret))
	case .Remove: status=Sec.SecKeychainItemDelete(item)
	}
	return
}

// Ask CoreText for a system face covering a representative string. Pass
// the owned bytes to Application.secondary_font and free after run returns.
system_font :: proc(sample: string) -> ([]byte,bool) {
	if sample=="" { return nil,false }
	value := CF.StringCreateWithBytes(nil,raw_data(sample),CF.Index(len(sample)),CF.StringEncoding(CF.StringBuiltInEncodings.UTF8),false)
	if value==nil { return nil,false }
	defer CF.Release(value)
	base := CT.FontCreateUIFontForLanguage(.System,16,nil)
	if base==nil { return nil,false }
	defer CF.Release(base)
	font := CT.FontCreateForString(base,value,{0,CF.StringGetLength(value)})
	if font==nil { return nil,false }
	defer CF.Release(font)
	url := CT.FontCopyAttribute(font,CT.kFontURLAttribute)
	if url==nil { return nil,false }
	defer CF.Release(url)
	buf: [4096]byte
	if !CF.URLGetFileSystemRepresentation(cast(CF.URLRef)url,true,&buf[0],len(buf)) { return nil,false }
	data,err := os.read_entire_file(string(cast(cstring)&buf[0]),context.allocator)
	return data,err==nil
}
