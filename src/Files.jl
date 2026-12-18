"""
### Arguments
Supply the path to a recorder folder.

### Returns
The result is `nothing` when the required files are present.

### Throws
An `ArgumentError` names the missing entry or the correct loader.
"""
function _check_recording(path::AbstractString)

    # Identify the folder before looking for hourly files -
    if !isdir(path)
        throw(ArgumentError("no folder at $path"))
    elseif isfile(joinpath(path, "download.json"))
        throw(ArgumentError("this folder holds a Kalshi download. Please use load(KalshiDownload, path)"))
    elseif isempty(_datafiles(path))
        throw(ArgumentError("no recorder data files in $(joinpath(path, "data"))"))
    elseif !isfile(joinpath(path, "events.jsonl"))
        throw(ArgumentError("no events.jsonl in $path"))
    end
    return nothing
end

"""
### Arguments
Supply the recorder folder containing the data directory.

### Returns
File paths follow UTC hour, numeric part and label order.

### Throws
A filesystem error reports an unreadable directory.
"""
function _datafiles(path::AbstractString)

    # Collect one entry per hour, part and recorder label -
    directory = joinpath(path, "data")
    files = Dict{Tuple{String,Int,String},String}()
    if !isdir(directory)
        return String[]
    end

    # Recognize only hourly files written by the recorder -
    for name in readdir(directory)

        # Only hourly recorder names carry a part and a label -
        m = match(r"^(.+)-(\d{4}-\d\d-\d\dT\d\d)(?:-part(\d+))?\.jsonl(\.gz)?$", name)
        file = joinpath(directory, name)
        if isnothing(m)
            continue
        end

        # A rotation between readdir and the file check can replace the listed path -
        if !isfile(file)
            if !isnothing(m[4]) || !isfile(file * ".gz")
                continue
            end
            file *= ".gz"
        end

        # An unsuffixed file is the first part of the hour -
        key = (m[2], parse(Int, something(m[3], "1")), m[1])
        if !endswith(file, ".gz") || !haskey(files, key)
            files[key] = file
        end
    end
    return [files[key] for key in sort!(collect(keys(files)))]
end

"""
### Arguments
Supply the path to a plain file or gzip archive.

### Returns
The vector contains all readable lines, including an unfinished last line.

### Throws
File errors propagate. A damaged archive emits a warning.
"""
function _lines(file::AbstractString)

    # The recorder can finish compressing a file after the directory listing -
    if !endswith(file, ".gz")
        try
            return readlines(file)
        catch err

            # Retry only a plain file that has been replaced by its archive -
            if isfile(file) || !isfile(file * ".gz")
                rethrow(err)
            end
            file *= ".gz"
        end
    end

    # Keep complete lines even if gzip reports a damaged trailer -
    output = IOBuffer()
    process = run(pipeline(ignorestatus(`gzip -dc -- $file`), stdout = output, stderr = devnull))
    if !success(process)
        @warn "gzip could not read all of $file. Kept the lines before the error."
    end
    return readlines(seekstart(output))
end

"""
### Arguments
Supply the folder that should hold a completed download.

### Returns
The result is `nothing` when both metadata and at least one data file exist.

### Throws
An `ArgumentError` identifies an unfinished download or the wrong folder.
"""
function _check_download(path::AbstractString)

    # Distinguish a recording from a download interrupted before publication -
    if !isdir(path)
        throw(ArgumentError("no folder at $path"))
    elseif isdir(joinpath(path, "data")) && isfile(joinpath(path, "events.jsonl"))
        throw(ArgumentError("this folder holds a Kalshi recording. Please use load(KalshiRecording, path)"))
    elseif !isfile(joinpath(path, "download.json"))
        throw(ArgumentError("no download.json in $path. This is an unfinished download"))
    end

    # One kind of data is sufficient -
    for name in ("candles", "trades")

        # A trades-only download can omit the candle directory and vice versa -
        dir = joinpath(path, name)
        if isdir(dir)

            # Ignore directories with a JSON suffix -
            for file in readdir(dir; join=true)

                # Even a market with no trades has a JSON file -
                if isfile(file) && endswith(file, ".json")
                    return nothing
                end
            end
        end
    end
    throw(ArgumentError("no candles/ or trades/ files in $path"))
end

"""
### Arguments
Supply the requested market tickers or the list read from the download metadata.

### Returns
Each ticker becomes one unique file name on case-insensitive filesystems.

### Throws
An `ArgumentError` identifies empty lists, duplicates or unsafe file names.
"""
function _tickers(markets)

    # Refuse directory components and file names that would alias one another -
    if !(markets isa AbstractVector) || isempty(markets)
        throw(ArgumentError("markets is empty or is not a list of tickers"))
    end
    names = String[]
    seen = Set{String}()
    for market in markets

        # Use a restricted alphabet for both the URL segment and file name -
        if !(market isa AbstractString) || !occursin(r"\A[A-Za-z0-9][A-Za-z0-9_.-]*\z", market)
            throw(ArgumentError("invalid market ticker $(repr(market))"))
        elseif lowercase(market) in seen
            throw(ArgumentError("duplicate market ticker $market"))
        end
        push!(names, market)
        push!(seen, lowercase(market))
    end
    return names
end
