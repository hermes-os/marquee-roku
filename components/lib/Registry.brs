' A registry section as the store object Profiles.brs reads and writes.

function regStore(section as string) as object
    return {
        sec: CreateObject("roRegistrySection", section),
        read: function(key as string) as dynamic
            if m.sec.Exists(key) then return m.sec.Read(key)
            return invalid
        end function,
        write: sub(key as string, value as string)
            m.sec.Write(key, value)
        end sub,
        remove: sub(key as string)
            m.sec.Delete(key)
        end sub,
        keys: function() as object
            return m.sec.GetKeyList()
        end function,
        flush: sub()
            m.sec.Flush()
        end sub
    }
end function
