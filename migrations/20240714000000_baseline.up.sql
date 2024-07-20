SET LOCAL check_function_bodies = false;
  DO $baseline$
  BEGIN
    IF to_regclass('public.users') IS NOT NULL THEN
      RAISE NOTICE 'baseline: schema exists, skipping';
      RETURN;
    END IF;
--
-- PostgreSQL database dump
--




--
-- Name: pg_trgm; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public;


--
-- Name: EXTENSION pg_trgm; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pg_trgm IS 'text similarity measurement and index searching based on trigrams';


--
-- Name: badge_medal_type_t; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.badge_medal_type_t AS ENUM (
    'bronze',
    'silver',
    'gold'
);


--
-- Name: oban_job_state; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.oban_job_state AS ENUM (
    'available',
    'scheduled',
    'executing',
    'retryable',
    'completed',
    'discarded',
    'cancelled'
);


--
-- Name: cache_user_activity_delete_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.cache_user_activity_delete_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF OLD.user_id IS NULL THEN
    RETURN OLD;
  END IF;

  UPDATE users
    SET activity = COALESCE((SELECT COUNT(*)
                             FROM messages
                             WHERE messages.user_id = OLD.user_id AND created_at >= NOW() - INTERVAL '30 days' AND deleted = false), 0)
    WHERE user_id = OLD.user_id;

  RETURN OLD;
END;
$$;


--
-- Name: cache_user_activity_insert_update_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.cache_user_activity_insert_update_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.user_id IS NULL THEN
    RETURN NEW;
  END IF;

  UPDATE users
    SET activity = COALESCE((SELECT COUNT(*)
                             FROM messages
                             WHERE messages.user_id = NEW.user_id AND created_at >= NOW() - INTERVAL '30 days' AND deleted = false), 0)
    WHERE user_id = NEW.user_id;

  RETURN NEW;
END;
$$;


--
-- Name: cache_user_score_delete_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.cache_user_score_delete_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  UPDATE users
    SET score = COALESCE((SELECT SUM(value) FROM scores WHERE scores.user_id = OLD.user_id), 0)
    WHERE user_id = OLD.user_id;

  RETURN NEW;
END;
$$;


--
-- Name: cache_user_score_insert_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.cache_user_score_insert_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  UPDATE users
    SET score = COALESCE((SELECT SUM(value) FROM scores WHERE scores.user_id = NEW.user_id), 0)
    WHERE user_id = NEW.user_id;

  RETURN NEW;
END;
$$;


--
-- Name: cache_user_score_update_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.cache_user_score_update_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  UPDATE users
    SET score = COALESCE((SELECT SUM(value) FROM scores WHERE scores.user_id = NEW.user_id), 0)
    WHERE user_id = NEW.user_id;

  IF NEW.user_id != OLD.user_id THEN
    UPDATE users
      SET score = COALESCE((SELECT SUM(value) FROM scores WHERE scores.user_id = OLD.user_id), 0)
      WHERE user_id = OLD.user_id;
  END IF;

  RETURN NEW;
END;
$$;


--
-- Name: count_messages_tag_delete_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.count_messages_tag_delete_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  UPDATE tags SET num_messages = num_messages - 1 WHERE tag_id = OLD.tag_id;
  RETURN NULL;
END;
$$;


--
-- Name: count_messages_tag_insert_trigger(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.count_messages_tag_insert_trigger() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  UPDATE tags SET num_messages = num_messages + 1 WHERE tag_id = NEW.tag_id;
  RETURN NEW;
END;
$$;


--
-- Name: gen_forum_stats(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.gen_forum_stats(p_forum_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_min TIMESTAMP WITHOUT TIME ZONE;
  v_max TIMESTAMP WITHOUT TIME ZONE;
  v_now TIMESTAMP WITHOUT TIME ZONE;
BEGIN
  DELETE FROM forum_stats WHERE forum_id = p_forum_id;

  v_min := (SELECT MIN(DATE_TRUNC('day', created_at)) FROM messages WHERE forum_id = p_forum_id);
  v_max := (SELECT NOW());

  v_now := v_min;
  while v_now < v_max LOOP
    INSERT INTO forum_stats (forum_id, moment, messages, threads)
      VALUES (p_forum_id, v_now,
              (SELECT COUNT(*) FROM messages WHERE forum_id = p_forum_id AND deleted = false AND created_at BETWEEN v_now AND ((v_now + interval '1 day') - interval '1 second')),
              (SELECT COUNT(*) FROM threads WHERE forum_id = p_forum_id AND deleted = false AND created_at BETWEEN v_now AND ((v_now + interval '1 day') - interval '1 second')));
    v_now := v_now + INTERVAL '1 day';
  END LOOP;

  RETURN 0;
END;
$$;


--
-- Name: messages__thread_set_latest_insert(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.messages__thread_set_latest_insert() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
      BEGIN
        UPDATE threads SET latest_message = COALESCE((SELECT MAX(created_at) FROM messages WHERE thread_id = threads.thread_id AND deleted = false),(SELECT MAX(created_at) FROM messages WHERE thread_id = threads.thread_id), '1970-01-01 00:00:00') WHERE thread_id = NEW.thread_id;
        RETURN NULL;
      END;
      $$;


--
-- Name: messages__thread_set_latest_update_delete(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.messages__thread_set_latest_update_delete() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
      BEGIN
        UPDATE threads SET latest_message = COALESCE((SELECT MAX(created_at) FROM messages WHERE thread_id = threads.thread_id AND deleted = false), (SELECT MAX(created_at) FROM messages WHERE thread_id = threads.thread_id), '1970-01-01 00:00:00') WHERE thread_id = OLD.thread_id;
        RETURN NULL;
      END;
      $$;


--
-- Name: oban_jobs_notify(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.oban_jobs_notify() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  channel text;
  notice json;
BEGIN
  IF NEW.state = 'available' THEN
    channel = 'public.oban_insert';
    notice = json_build_object('queue', NEW.queue, 'state', NEW.state);

    PERFORM pg_notify(channel, notice::text);
  END IF;

  RETURN NULL;
END;
$$;


--
-- Name: search_document_before_insert(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.search_document_before_insert() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  NEW.ts_author = to_tsvector('simple', NEW.author);
  NEW.ts_title = to_tsvector(NEW.lang::regconfig, NEW.title);
  NEW.ts_content = to_tsvector(NEW.lang::regconfig, NEW.content);
  NEW.ts_document = setweight(to_tsvector(NEW.lang::regconfig, NEW.author), 'A')  || setweight(to_tsvector(NEW.lang::regconfig, NEW.title), 'B') || setweight(to_tsvector(NEW.lang::regconfig, NEW.content), 'B');

  RETURN NEW;
END;
$$;


--
-- Name: settings_unique_check__insert(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.settings_unique_check__insert() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
      DECLARE
        global_id BIGINT;
      BEGIN
        IF NEW.user_id IS NOT NULL AND NEW.forum_id IS NULL THEN
          IF NEW.user_id IN (
              SELECT user_id FROM settings WHERE user_id = NEW.user_id AND forum_id IS NULL
            ) THEN
            RAISE EXCEPTION 'Uniqueness violation on column id (%)', NEW.setting_id;
          END IF;
        END IF;

        IF NEW.user_id IS NULL AND NEW.forum_id IS NOT NULL THEN
          IF NEW.forum_id IN (
              SELECT forum_id FROM settings WHERE forum_id = NEW.forum_id AND user_id IS NULL
            ) THEN
            RAISE EXCEPTION 'Uniqueness violation on column id (%)', NEW.setting_id;
          END IF;
        END IF;

        IF NEW.user_id IS NULL AND NEW.forum_id IS NULL THEN
          SELECT setting_id FROM settings WHERE forum_id IS NULL AND user_id IS NULL INTO global_id;

          IF global_id IS NOT NULL THEN
            RAISE EXCEPTION 'Uniqueness violation on column id (%)', NEW.setting_id;
          END IF;
        END IF;

        RETURN NEW;
      END;
      $$;


--
-- Name: settings_unique_check__update(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.settings_unique_check__update() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
      DECLARE
        global_id BIGINT;
      BEGIN
        IF NEW.user_id IS NOT NULL AND NEW.forum_id IS NULL AND NEW.user_id != OLD.user_id THEN
          IF NEW.user_id IN (
              SELECT user_id FROM settings WHERE user_id = NEW.user_id AND forum_id IS NULL
            ) THEN
            RAISE EXCEPTION 'Uniqueness violation on column id (%)', NEW.setting_id;
          END IF;
        END IF;

        IF NEW.user_id IS NULL AND NEW.forum_id IS NOT NULL AND NEW.forum_id != OLD.forum_id THEN
          IF NEW.forum_id IN (
              SELECT forum_id FROM settings WHERE forum_id = NEW.forum_id AND user_id IS NULL
            ) THEN
            RAISE EXCEPTION 'Uniqueness violation on column id (%)', NEW.setting_id;
          END IF;
        END IF;

        IF NEW.user_id IS NULL AND NEW.forum_id IS NULL THEN
          SELECT setting_id FROM settings WHERE forum_id IS NULL AND user_id IS NULL INTO global_id;

          IF global_id IS NOT NULL AND global_id != NEW.setting_id THEN
            RAISE EXCEPTION 'Uniqueness violation on column id (%)', NEW.setting_id;
          END IF;
        END IF;

        RETURN NEW;
      END;
      $$;


--
-- Name: timestamp2local(timestamp without time zone, character varying); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.timestamp2local(ts_p timestamp without time zone, tz_p character varying) RETURNS timestamp with time zone
    LANGUAGE plpgsql
    AS $$
BEGIN
  RETURN (SELECT (ts_p AT TIME ZONE 'UTC') AT TIME ZONE tz_p);
END;
$$;




--
-- Name: advent_calendar_days; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.advent_calendar_days (
    id bigint NOT NULL,
    date date NOT NULL,
    subject character varying(255) NOT NULL,
    author character varying(255) NOT NULL,
    user_id bigint,
    link character varying(255),
    content text,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL
);


--
-- Name: advent_calendar_days_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.advent_calendar_days_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: advent_calendar_days_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.advent_calendar_days_id_seq OWNED BY public.advent_calendar_days.id;


--
-- Name: attendees; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.attendees (
    attendee_id integer NOT NULL,
    event_id integer NOT NULL,
    user_id bigint,
    name text NOT NULL,
    comment text,
    starts_at text,
    planned_start timestamp without time zone,
    planned_arrival timestamp without time zone NOT NULL,
    seats integer,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    planned_leave timestamp without time zone
);


--
-- Name: attendees_attendee_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.attendees_attendee_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: attendees_attendee_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.attendees_attendee_id_seq OWNED BY public.attendees.attendee_id;


--
-- Name: auditing; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auditing (
    auditing_id bigint NOT NULL,
    relation character varying(120) NOT NULL,
    relid bigint NOT NULL,
    act text NOT NULL,
    contents json NOT NULL,
    user_id integer,
    created_at timestamp without time zone NOT NULL
);


--
-- Name: auditing_auditing_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.auditing_auditing_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: auditing_auditing_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.auditing_auditing_id_seq OWNED BY public.auditing.auditing_id;


--
-- Name: badge_groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.badge_groups (
    badge_group_id integer NOT NULL,
    name text NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL
);


--
-- Name: badge_groups_badge_group_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.badge_groups_badge_group_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: badge_groups_badge_group_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.badge_groups_badge_group_id_seq OWNED BY public.badge_groups.badge_group_id;


--
-- Name: badges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.badges (
    badge_id integer NOT NULL,
    score_needed integer,
    name character varying NOT NULL,
    description text,
    slug character varying NOT NULL,
    badge_medal_type public.badge_medal_type_t DEFAULT 'bronze'::public.badge_medal_type_t NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    badge_type character varying(250) NOT NULL,
    "order" integer DEFAULT 0 NOT NULL
);


--
-- Name: badges_badge_groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.badges_badge_groups (
    badges_badge_group_id integer NOT NULL,
    badge_group_id integer NOT NULL,
    badge_id integer NOT NULL
);


--
-- Name: badges_badge_groups_badges_badge_group_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.badges_badge_groups_badges_badge_group_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: badges_badge_groups_badges_badge_group_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.badges_badge_groups_badges_badge_group_id_seq OWNED BY public.badges_badge_groups.badges_badge_group_id;


--
-- Name: badges_badge_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.badges_badge_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: badges_badge_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.badges_badge_id_seq OWNED BY public.badges.badge_id;


--
-- Name: badges_users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.badges_users (
    badge_user_id bigint NOT NULL,
    user_id integer NOT NULL,
    badge_id integer NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    active boolean DEFAULT true NOT NULL
);


--
-- Name: badges_users_badge_user_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.badges_users_badge_user_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: badges_users_badge_user_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.badges_users_badge_user_id_seq OWNED BY public.badges_users.badge_user_id;


--
-- Name: cites; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cites (
    cite_id bigint NOT NULL,
    old_id integer,
    user_id integer,
    message_id integer,
    url text NOT NULL,
    author text NOT NULL,
    creator text,
    cite text NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    cite_date timestamp without time zone NOT NULL,
    archived boolean DEFAULT false NOT NULL,
    creator_user_id integer
);


--
-- Name: cites_cite_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cites_cite_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cites_cite_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cites_cite_id_seq OWNED BY public.cites.cite_id;


--
-- Name: cites_votes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cites_votes (
    cite_vote_id bigint NOT NULL,
    cite_id bigint NOT NULL,
    user_id integer NOT NULL,
    vote_type integer,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL
);


--
-- Name: cites_votes_cite_vote_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cites_votes_cite_vote_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cites_votes_cite_vote_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cites_votes_cite_vote_id_seq OWNED BY public.cites_votes.cite_vote_id;


--
-- Name: events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.events (
    event_id integer NOT NULL,
    name text NOT NULL,
    description text NOT NULL,
    location text,
    maps_link text,
    start_date date NOT NULL,
    end_date date NOT NULL,
    visible boolean NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL
);


--
-- Name: events_event_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.events_event_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: events_event_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.events_event_id_seq OWNED BY public.events.event_id;


--
-- Name: forum_stats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.forum_stats (
    forum_stat_id integer NOT NULL,
    forum_id integer NOT NULL,
    moment date NOT NULL,
    messages integer NOT NULL,
    threads integer NOT NULL
);


--
-- Name: forum_stats_forum_stat_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.forum_stats_forum_stat_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: forum_stats_forum_stat_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.forum_stats_forum_stat_id_seq OWNED BY public.forum_stats.forum_stat_id;


--
-- Name: forums; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.forums (
    forum_id bigint NOT NULL,
    slug character varying(255) NOT NULL,
    short_name character varying(255) NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    name character varying NOT NULL,
    description character varying,
    standard_permission character varying(50) DEFAULT 'private'::character varying NOT NULL,
    keywords character varying(255),
    "position" integer DEFAULT 0 NOT NULL,
    active boolean DEFAULT true NOT NULL,
    visible boolean DEFAULT true NOT NULL,
    type character varying(255) DEFAULT 'forum'::character varying NOT NULL
);


--
-- Name: forums_forum_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.forums_forum_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: forums_forum_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.forums_forum_id_seq OWNED BY public.forums.forum_id;


--
-- Name: forums_groups_permissions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.forums_groups_permissions (
    forum_group_permission_id bigint NOT NULL,
    permission character varying(50) NOT NULL,
    group_id bigint NOT NULL,
    forum_id bigint NOT NULL
);


--
-- Name: forums_groups_permissions_forum_group_permission_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.forums_groups_permissions_forum_group_permission_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: forums_groups_permissions_forum_group_permission_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.forums_groups_permissions_forum_group_permission_id_seq OWNED BY public.forums_groups_permissions.forum_group_permission_id;


--
-- Name: groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.groups (
    group_id bigint NOT NULL,
    name character varying(255) NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL
);


--
-- Name: groups_group_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.groups_group_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: groups_group_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.groups_group_id_seq OWNED BY public.groups.group_id;


--
-- Name: groups_users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.groups_users (
    group_user_id bigint NOT NULL,
    group_id bigint NOT NULL,
    user_id bigint NOT NULL
);


--
-- Name: groups_users_group_user_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.groups_users_group_user_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: groups_users_group_user_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.groups_users_group_user_id_seq OWNED BY public.groups_users.group_user_id;


--
-- Name: interesting_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.interesting_messages (
    interesting_message_id bigint NOT NULL,
    message_id bigint NOT NULL,
    user_id bigint NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL
);


--
-- Name: interesting_messages_interesting_message_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.interesting_messages_interesting_message_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: interesting_messages_interesting_message_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.interesting_messages_interesting_message_id_seq OWNED BY public.interesting_messages.interesting_message_id;


--
-- Name: invisible_threads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.invisible_threads (
    invisible_thread_id bigint NOT NULL,
    user_id integer NOT NULL,
    thread_id bigint NOT NULL
);


--
-- Name: invisible_threads_invisible_thread_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.invisible_threads_invisible_thread_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: invisible_threads_invisible_thread_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.invisible_threads_invisible_thread_id_seq OWNED BY public.invisible_threads.invisible_thread_id;


--
-- Name: media; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.media (
    medium_id bigint NOT NULL,
    filename character varying NOT NULL,
    orig_name character varying NOT NULL,
    content_type character varying NOT NULL,
    owner_id integer,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL
);


--
-- Name: media_medium_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.media_medium_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: media_medium_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.media_medium_id_seq OWNED BY public.media.medium_id;


--
-- Name: message_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.message_versions (
    message_version_id bigint NOT NULL,
    message_id bigint NOT NULL,
    subject text NOT NULL,
    content text NOT NULL,
    user_id bigint,
    created_at timestamp without time zone NOT NULL,
    author text NOT NULL
);


--
-- Name: message_versions_message_version_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.message_versions_message_version_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: message_versions_message_version_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.message_versions_message_version_id_seq OWNED BY public.message_versions.message_version_id;


--
-- Name: messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.messages (
    message_id bigint NOT NULL,
    thread_id bigint NOT NULL,
    forum_id bigint NOT NULL,
    upvotes integer DEFAULT 0 NOT NULL,
    downvotes integer DEFAULT 0 NOT NULL,
    deleted boolean DEFAULT false NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    mid bigint,
    user_id bigint,
    parent_id bigint,
    author character varying NOT NULL,
    email character varying,
    homepage character varying,
    subject character varying NOT NULL,
    content character varying NOT NULL,
    flags jsonb,
    uuid character varying(250),
    ip character varying(255),
    editor_id bigint,
    format character varying(100) DEFAULT 'markdown'::character varying NOT NULL,
    edit_author text,
    problematic_site character varying,
    thumbnail character varying(255),
    excerpt text,
    draft boolean DEFAULT false NOT NULL,
    thumbnail_alt character varying(255)
);


--
-- Name: messages_media; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.messages_media (
    id bigint NOT NULL,
    message_id bigint,
    medium_id bigint
);


--
-- Name: messages_media_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.messages_media_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: messages_media_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.messages_media_id_seq OWNED BY public.messages_media.id;


--
-- Name: messages_message_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.messages_message_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: messages_message_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.messages_message_id_seq OWNED BY public.messages.message_id;


--
-- Name: messages_tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.messages_tags (
    message_tag_id bigint NOT NULL,
    message_id bigint NOT NULL,
    tag_id bigint NOT NULL
);


--
-- Name: messages_tags_message_tag_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.messages_tags_message_tag_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: messages_tags_message_tag_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.messages_tags_message_tag_id_seq OWNED BY public.messages_tags.message_tag_id;


--
-- Name: moderation_queue; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.moderation_queue (
    moderation_queue_entry_id bigint NOT NULL,
    message_id bigint NOT NULL,
    cleared boolean DEFAULT false NOT NULL,
    reported integer NOT NULL,
    reason character varying NOT NULL,
    duplicate_url character varying,
    custom_reason character varying,
    resolution text,
    resolution_action character varying(250),
    closer_name character varying(255),
    closer_id integer,
    created_at timestamp without time zone,
    updated_at timestamp without time zone
);


--
-- Name: moderation_queue_moderation_queue_entry_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.moderation_queue_moderation_queue_entry_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: moderation_queue_moderation_queue_entry_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.moderation_queue_moderation_queue_entry_id_seq OWNED BY public.moderation_queue.moderation_queue_entry_id;


--
-- Name: notifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.notifications (
    notification_id bigint NOT NULL,
    recipient_id bigint NOT NULL,
    is_read boolean DEFAULT false NOT NULL,
    subject character varying(250) NOT NULL,
    path character varying(250) NOT NULL,
    icon character varying(250),
    oid bigint NOT NULL,
    otype character varying(100) NOT NULL,
    created_at timestamp without time zone,
    updated_at timestamp without time zone,
    description text
);


--
-- Name: notifications_notification_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.notifications_notification_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: notifications_notification_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.notifications_notification_id_seq OWNED BY public.notifications.notification_id;


--
-- Name: oban_beats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.oban_beats (
    node text NOT NULL,
    queue text NOT NULL,
    nonce text NOT NULL,
    "limit" integer NOT NULL,
    paused boolean DEFAULT false NOT NULL,
    running bigint[] DEFAULT ARRAY[]::integer[] NOT NULL,
    inserted_at timestamp without time zone DEFAULT timezone('UTC'::text, now()) NOT NULL,
    started_at timestamp without time zone NOT NULL
);


--
-- Name: oban_jobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.oban_jobs (
    id bigint NOT NULL,
    queue text DEFAULT 'default'::text NOT NULL,
    worker text NOT NULL,
    args jsonb DEFAULT '{}'::jsonb NOT NULL,
    errors jsonb[] DEFAULT ARRAY[]::jsonb[] NOT NULL,
    attempt integer DEFAULT 0 NOT NULL,
    max_attempts integer DEFAULT 20 NOT NULL,
    inserted_at timestamp without time zone DEFAULT timezone('UTC'::text, now()) NOT NULL,
    scheduled_at timestamp without time zone DEFAULT timezone('UTC'::text, now()) NOT NULL,
    attempted_at timestamp without time zone,
    completed_at timestamp without time zone,
    attempted_by text[],
    discarded_at timestamp without time zone,
    priority integer DEFAULT 0 NOT NULL,
    tags character varying(255)[] DEFAULT ARRAY[]::character varying[],
    meta jsonb DEFAULT '{}'::jsonb,
    cancelled_at timestamp without time zone,
    state public.oban_job_state DEFAULT 'available'::public.oban_job_state NOT NULL,
    CONSTRAINT attempt_range CHECK (((attempt >= 0) AND (attempt <= max_attempts))),
    CONSTRAINT positive_max_attempts CHECK ((max_attempts > 0)),
    CONSTRAINT priority_range CHECK (((priority >= 0) AND (priority <= 3))),
    CONSTRAINT queue_length CHECK (((char_length(queue) > 0) AND (char_length(queue) < 128))),
    CONSTRAINT worker_length CHECK (((char_length(worker) > 0) AND (char_length(worker) < 128)))
);


--
-- Name: TABLE oban_jobs; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.oban_jobs IS '11';


--
-- Name: oban_jobs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.oban_jobs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: oban_jobs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.oban_jobs_id_seq OWNED BY public.oban_jobs.id;


--
-- Name: oban_peers; Type: TABLE; Schema: public; Owner: -
--

CREATE UNLOGGED TABLE public.oban_peers (
    name text NOT NULL,
    node text NOT NULL,
    started_at timestamp without time zone NOT NULL,
    expires_at timestamp without time zone NOT NULL
);


--
-- Name: opened_closed_threads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.opened_closed_threads (
    opened_closed_thread_id bigint NOT NULL,
    user_id integer NOT NULL,
    thread_id bigint NOT NULL,
    state character varying(10) NOT NULL
);


--
-- Name: opened_closed_threads_opened_closed_thread_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.opened_closed_threads_opened_closed_thread_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: opened_closed_threads_opened_closed_thread_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.opened_closed_threads_opened_closed_thread_id_seq OWNED BY public.opened_closed_threads.opened_closed_thread_id;


--
-- Name: priv_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.priv_messages (
    priv_message_id bigint NOT NULL,
    sender_id bigint,
    recipient_id bigint,
    owner_id bigint,
    is_read boolean DEFAULT false NOT NULL,
    subject character varying(250) NOT NULL,
    body text NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    sender_name character varying NOT NULL,
    recipient_name character varying NOT NULL,
    thread_id bigint NOT NULL
);


--
-- Name: priv_messages_priv_message_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.priv_messages_priv_message_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: priv_messages_priv_message_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.priv_messages_priv_message_id_seq OWNED BY public.priv_messages.priv_message_id;


--
-- Name: priv_messages_thread_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.priv_messages_thread_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: priv_messages_thread_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.priv_messages_thread_id_seq OWNED BY public.priv_messages.thread_id;


--
-- Name: read_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.read_messages (
    read_message_id bigint NOT NULL,
    user_id integer NOT NULL,
    message_id bigint NOT NULL
);


--
-- Name: read_messages_read_message_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.read_messages_read_message_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: read_messages_read_message_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.read_messages_read_message_id_seq OWNED BY public.read_messages.read_message_id;


--
-- Name: redirections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.redirections (
    redirection_id bigint NOT NULL,
    path character varying NOT NULL,
    destination character varying NOT NULL,
    http_status integer NOT NULL,
    comment text
);


--
-- Name: redirections_redirection_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.redirections_redirection_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: redirections_redirection_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.redirections_redirection_id_seq OWNED BY public.redirections.redirection_id;


--
-- Name: scores; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.scores (
    score_id bigint NOT NULL,
    user_id bigint NOT NULL,
    vote_id bigint,
    value integer NOT NULL,
    created_at timestamp without time zone NOT NULL,
    message_id bigint
);


--
-- Name: scores_score_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.scores_score_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: scores_score_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.scores_score_id_seq OWNED BY public.scores.score_id;


--
-- Name: search_documents; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.search_documents (
    search_document_id bigint NOT NULL,
    search_section_id integer NOT NULL,
    reference_id bigint,
    forum_id bigint,
    user_id bigint,
    url text NOT NULL,
    relevance double precision NOT NULL,
    author text NOT NULL,
    title text NOT NULL,
    content text NOT NULL,
    ts_title tsvector NOT NULL,
    ts_content tsvector NOT NULL,
    ts_document tsvector NOT NULL,
    document_created timestamp without time zone,
    lang text NOT NULL,
    tags text[] NOT NULL,
    ts_author tsvector NOT NULL
);


--
-- Name: search_documents_search_document_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.search_documents_search_document_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: search_documents_search_document_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.search_documents_search_document_id_seq OWNED BY public.search_documents.search_document_id;


--
-- Name: search_sections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.search_sections (
    search_section_id integer NOT NULL,
    name text NOT NULL,
    "position" integer NOT NULL,
    active_by_default boolean DEFAULT false NOT NULL,
    forum_id bigint,
    section_type character varying(255)
);


--
-- Name: search_sections_search_section_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.search_sections_search_section_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: search_sections_search_section_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.search_sections_search_section_id_seq OWNED BY public.search_sections.search_section_id;


--
-- Name: settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.settings (
    setting_id bigint NOT NULL,
    forum_id bigint,
    user_id bigint,
    options jsonb
);


--
-- Name: settings_setting_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.settings_setting_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: settings_setting_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.settings_setting_id_seq OWNED BY public.settings.setting_id;


--
-- Name: subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.subscriptions (
    subscription_id integer NOT NULL,
    user_id integer,
    message_id integer
);


--
-- Name: subscriptions_subscription_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.subscriptions_subscription_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: subscriptions_subscription_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.subscriptions_subscription_id_seq OWNED BY public.subscriptions.subscription_id;


--
-- Name: tag_synonyms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tag_synonyms (
    tag_synonym_id bigint NOT NULL,
    tag_id bigint NOT NULL,
    synonym character varying(250) NOT NULL
);


--
-- Name: tag_synonyms_tag_synonym_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tag_synonyms_tag_synonym_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tag_synonyms_tag_synonym_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tag_synonyms_tag_synonym_id_seq OWNED BY public.tag_synonyms.tag_synonym_id;


--
-- Name: tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tags (
    tag_id bigint NOT NULL,
    tag_name character varying NOT NULL,
    slug character varying NOT NULL,
    num_messages bigint DEFAULT 0 NOT NULL,
    suggest boolean DEFAULT true NOT NULL
)
WITH (fillfactor='90');


--
-- Name: tags_tag_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tags_tag_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tags_tag_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tags_tag_id_seq OWNED BY public.tags.tag_id;


--
-- Name: threads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.threads (
    thread_id bigint NOT NULL,
    slug character varying(255) NOT NULL,
    forum_id bigint NOT NULL,
    archived boolean DEFAULT false NOT NULL,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    tid bigint,
    message_id bigint,
    deleted boolean DEFAULT false NOT NULL,
    sticky boolean DEFAULT false NOT NULL,
    flags jsonb,
    latest_message timestamp without time zone NOT NULL
);


--
-- Name: threads_thread_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.threads_thread_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: threads_thread_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.threads_thread_id_seq OWNED BY public.threads.thread_id;


--
-- Name: twitter_authorizations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.twitter_authorizations (
    twitter_authorization_id integer NOT NULL,
    user_id integer,
    token text NOT NULL,
    secret text NOT NULL
);


--
-- Name: twitter_authorizations_twitter_authorization_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.twitter_authorizations_twitter_authorization_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: twitter_authorizations_twitter_authorization_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.twitter_authorizations_twitter_authorization_id_seq OWNED BY public.twitter_authorizations.twitter_authorization_id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    user_id bigint NOT NULL,
    username character varying(255) NOT NULL,
    email character varying(255),
    unconfirmed_email character varying(255),
    admin boolean,
    active boolean DEFAULT true NOT NULL,
    encrypted_password character varying(255) DEFAULT ''::character varying NOT NULL,
    remember_created_at timestamp without time zone,
    reset_password_token character varying(255),
    reset_password_sent_at timestamp without time zone,
    confirmation_token character varying(255),
    confirmed_at timestamp without time zone,
    confirmation_sent_at timestamp without time zone,
    created_at timestamp without time zone NOT NULL,
    updated_at timestamp without time zone NOT NULL,
    authentication_token character varying(255),
    avatar_file_name character varying(255),
    avatar_content_type character varying(255),
    avatar_file_size integer,
    avatar_updated_at timestamp without time zone,
    score integer DEFAULT 0 NOT NULL,
    activity integer DEFAULT 0 NOT NULL,
    confirmation_captcha character varying,
    last_visit timestamp without time zone,
    inactivity_notification_sent_at timestamp(0) without time zone
);


--
-- Name: users_user_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.users_user_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: users_user_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.users_user_id_seq OWNED BY public.users.user_id;


--
-- Name: votes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.votes (
    vote_id bigint NOT NULL,
    user_id bigint NOT NULL,
    message_id bigint NOT NULL,
    vtype character varying(50) NOT NULL
);


--
-- Name: votes_vote_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.votes_vote_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: votes_vote_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.votes_vote_id_seq OWNED BY public.votes.vote_id;


--
-- Name: advent_calendar_days id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.advent_calendar_days ALTER COLUMN id SET DEFAULT nextval('public.advent_calendar_days_id_seq'::regclass);


--
-- Name: attendees attendee_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.attendees ALTER COLUMN attendee_id SET DEFAULT nextval('public.attendees_attendee_id_seq'::regclass);


--
-- Name: auditing auditing_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditing ALTER COLUMN auditing_id SET DEFAULT nextval('public.auditing_auditing_id_seq'::regclass);


--
-- Name: badge_groups badge_group_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badge_groups ALTER COLUMN badge_group_id SET DEFAULT nextval('public.badge_groups_badge_group_id_seq'::regclass);


--
-- Name: badges badge_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges ALTER COLUMN badge_id SET DEFAULT nextval('public.badges_badge_id_seq'::regclass);


--
-- Name: badges_badge_groups badges_badge_group_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges_badge_groups ALTER COLUMN badges_badge_group_id SET DEFAULT nextval('public.badges_badge_groups_badges_badge_group_id_seq'::regclass);


--
-- Name: badges_users badge_user_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges_users ALTER COLUMN badge_user_id SET DEFAULT nextval('public.badges_users_badge_user_id_seq'::regclass);


--
-- Name: cites cite_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites ALTER COLUMN cite_id SET DEFAULT nextval('public.cites_cite_id_seq'::regclass);


--
-- Name: cites_votes cite_vote_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites_votes ALTER COLUMN cite_vote_id SET DEFAULT nextval('public.cites_votes_cite_vote_id_seq'::regclass);


--
-- Name: events event_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.events ALTER COLUMN event_id SET DEFAULT nextval('public.events_event_id_seq'::regclass);


--
-- Name: forum_stats forum_stat_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_stats ALTER COLUMN forum_stat_id SET DEFAULT nextval('public.forum_stats_forum_stat_id_seq'::regclass);


--
-- Name: forums forum_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forums ALTER COLUMN forum_id SET DEFAULT nextval('public.forums_forum_id_seq'::regclass);


--
-- Name: forums_groups_permissions forum_group_permission_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forums_groups_permissions ALTER COLUMN forum_group_permission_id SET DEFAULT nextval('public.forums_groups_permissions_forum_group_permission_id_seq'::regclass);


--
-- Name: groups group_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.groups ALTER COLUMN group_id SET DEFAULT nextval('public.groups_group_id_seq'::regclass);


--
-- Name: groups_users group_user_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.groups_users ALTER COLUMN group_user_id SET DEFAULT nextval('public.groups_users_group_user_id_seq'::regclass);


--
-- Name: interesting_messages interesting_message_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.interesting_messages ALTER COLUMN interesting_message_id SET DEFAULT nextval('public.interesting_messages_interesting_message_id_seq'::regclass);


--
-- Name: invisible_threads invisible_thread_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invisible_threads ALTER COLUMN invisible_thread_id SET DEFAULT nextval('public.invisible_threads_invisible_thread_id_seq'::regclass);


--
-- Name: media medium_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.media ALTER COLUMN medium_id SET DEFAULT nextval('public.media_medium_id_seq'::regclass);


--
-- Name: message_versions message_version_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_versions ALTER COLUMN message_version_id SET DEFAULT nextval('public.message_versions_message_version_id_seq'::regclass);


--
-- Name: messages message_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages ALTER COLUMN message_id SET DEFAULT nextval('public.messages_message_id_seq'::regclass);


--
-- Name: messages_media id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages_media ALTER COLUMN id SET DEFAULT nextval('public.messages_media_id_seq'::regclass);


--
-- Name: messages_tags message_tag_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages_tags ALTER COLUMN message_tag_id SET DEFAULT nextval('public.messages_tags_message_tag_id_seq'::regclass);


--
-- Name: moderation_queue moderation_queue_entry_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.moderation_queue ALTER COLUMN moderation_queue_entry_id SET DEFAULT nextval('public.moderation_queue_moderation_queue_entry_id_seq'::regclass);


--
-- Name: notifications notification_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications ALTER COLUMN notification_id SET DEFAULT nextval('public.notifications_notification_id_seq'::regclass);


--
-- Name: oban_jobs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.oban_jobs ALTER COLUMN id SET DEFAULT nextval('public.oban_jobs_id_seq'::regclass);


--
-- Name: opened_closed_threads opened_closed_thread_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opened_closed_threads ALTER COLUMN opened_closed_thread_id SET DEFAULT nextval('public.opened_closed_threads_opened_closed_thread_id_seq'::regclass);


--
-- Name: priv_messages priv_message_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.priv_messages ALTER COLUMN priv_message_id SET DEFAULT nextval('public.priv_messages_priv_message_id_seq'::regclass);


--
-- Name: priv_messages thread_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.priv_messages ALTER COLUMN thread_id SET DEFAULT nextval('public.priv_messages_thread_id_seq'::regclass);


--
-- Name: read_messages read_message_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.read_messages ALTER COLUMN read_message_id SET DEFAULT nextval('public.read_messages_read_message_id_seq'::regclass);


--
-- Name: redirections redirection_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.redirections ALTER COLUMN redirection_id SET DEFAULT nextval('public.redirections_redirection_id_seq'::regclass);


--
-- Name: scores score_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.scores ALTER COLUMN score_id SET DEFAULT nextval('public.scores_score_id_seq'::regclass);


--
-- Name: search_documents search_document_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_documents ALTER COLUMN search_document_id SET DEFAULT nextval('public.search_documents_search_document_id_seq'::regclass);


--
-- Name: search_sections search_section_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_sections ALTER COLUMN search_section_id SET DEFAULT nextval('public.search_sections_search_section_id_seq'::regclass);


--
-- Name: settings setting_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.settings ALTER COLUMN setting_id SET DEFAULT nextval('public.settings_setting_id_seq'::regclass);


--
-- Name: subscriptions subscription_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions ALTER COLUMN subscription_id SET DEFAULT nextval('public.subscriptions_subscription_id_seq'::regclass);


--
-- Name: tag_synonyms tag_synonym_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tag_synonyms ALTER COLUMN tag_synonym_id SET DEFAULT nextval('public.tag_synonyms_tag_synonym_id_seq'::regclass);


--
-- Name: tags tag_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags ALTER COLUMN tag_id SET DEFAULT nextval('public.tags_tag_id_seq'::regclass);


--
-- Name: threads thread_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.threads ALTER COLUMN thread_id SET DEFAULT nextval('public.threads_thread_id_seq'::regclass);


--
-- Name: twitter_authorizations twitter_authorization_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.twitter_authorizations ALTER COLUMN twitter_authorization_id SET DEFAULT nextval('public.twitter_authorizations_twitter_authorization_id_seq'::regclass);


--
-- Name: users user_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users ALTER COLUMN user_id SET DEFAULT nextval('public.users_user_id_seq'::regclass);


--
-- Name: votes vote_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.votes ALTER COLUMN vote_id SET DEFAULT nextval('public.votes_vote_id_seq'::regclass);


--
-- Name: advent_calendar_days advent_calendar_days_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.advent_calendar_days
    ADD CONSTRAINT advent_calendar_days_pkey PRIMARY KEY (id);


--
-- Name: attendees attendees_event_id_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.attendees
    ADD CONSTRAINT attendees_event_id_user_id_key UNIQUE (event_id, user_id);


--
-- Name: attendees attendees_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.attendees
    ADD CONSTRAINT attendees_pkey PRIMARY KEY (attendee_id);


--
-- Name: auditing auditing_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditing
    ADD CONSTRAINT auditing_pkey PRIMARY KEY (auditing_id);


--
-- Name: badge_groups badge_groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badge_groups
    ADD CONSTRAINT badge_groups_pkey PRIMARY KEY (badge_group_id);


--
-- Name: badges_badge_groups badges_badge_groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges_badge_groups
    ADD CONSTRAINT badges_badge_groups_pkey PRIMARY KEY (badges_badge_group_id);


--
-- Name: badges badges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges
    ADD CONSTRAINT badges_pkey PRIMARY KEY (badge_id);


--
-- Name: badges badges_slug_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges
    ADD CONSTRAINT badges_slug_key UNIQUE (slug);


--
-- Name: badges_users badges_users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges_users
    ADD CONSTRAINT badges_users_pkey PRIMARY KEY (badge_user_id);


--
-- Name: cites cites_old_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites
    ADD CONSTRAINT cites_old_id_key UNIQUE (old_id);


--
-- Name: cites cites_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites
    ADD CONSTRAINT cites_pkey PRIMARY KEY (cite_id);


--
-- Name: cites_votes cites_votes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites_votes
    ADD CONSTRAINT cites_votes_pkey PRIMARY KEY (cite_vote_id);


--
-- Name: events events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (event_id);


--
-- Name: forum_stats forum_stats_forum_id_moment_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_stats
    ADD CONSTRAINT forum_stats_forum_id_moment_key UNIQUE (forum_id, moment);


--
-- Name: forum_stats forum_stats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_stats
    ADD CONSTRAINT forum_stats_pkey PRIMARY KEY (forum_stat_id);


--
-- Name: forums_groups_permissions forums_groups_permissions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forums_groups_permissions
    ADD CONSTRAINT forums_groups_permissions_pkey PRIMARY KEY (forum_group_permission_id);


--
-- Name: forums forums_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forums
    ADD CONSTRAINT forums_pkey PRIMARY KEY (forum_id);


--
-- Name: groups groups_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.groups
    ADD CONSTRAINT groups_name_key UNIQUE (name);


--
-- Name: groups groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.groups
    ADD CONSTRAINT groups_pkey PRIMARY KEY (group_id);


--
-- Name: groups_users groups_users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.groups_users
    ADD CONSTRAINT groups_users_pkey PRIMARY KEY (group_user_id);


--
-- Name: interesting_messages interesting_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.interesting_messages
    ADD CONSTRAINT interesting_messages_pkey PRIMARY KEY (interesting_message_id);


--
-- Name: invisible_threads invisible_threads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invisible_threads
    ADD CONSTRAINT invisible_threads_pkey PRIMARY KEY (invisible_thread_id);


--
-- Name: media media_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.media
    ADD CONSTRAINT media_pkey PRIMARY KEY (medium_id);


--
-- Name: message_versions message_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_versions
    ADD CONSTRAINT message_versions_pkey PRIMARY KEY (message_version_id);


--
-- Name: messages_media messages_media_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages_media
    ADD CONSTRAINT messages_media_pkey PRIMARY KEY (id);


--
-- Name: messages messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_pkey PRIMARY KEY (message_id);


--
-- Name: messages_tags messages_tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages_tags
    ADD CONSTRAINT messages_tags_pkey PRIMARY KEY (message_tag_id);


--
-- Name: moderation_queue moderation_queue_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.moderation_queue
    ADD CONSTRAINT moderation_queue_pkey PRIMARY KEY (moderation_queue_entry_id);


--
-- Name: notifications notifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (notification_id);


--
-- Name: oban_jobs oban_jobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.oban_jobs
    ADD CONSTRAINT oban_jobs_pkey PRIMARY KEY (id);


--
-- Name: oban_peers oban_peers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.oban_peers
    ADD CONSTRAINT oban_peers_pkey PRIMARY KEY (name);


--
-- Name: opened_closed_threads opened_closed_threads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opened_closed_threads
    ADD CONSTRAINT opened_closed_threads_pkey PRIMARY KEY (opened_closed_thread_id);


--
-- Name: priv_messages priv_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.priv_messages
    ADD CONSTRAINT priv_messages_pkey PRIMARY KEY (priv_message_id);


--
-- Name: read_messages read_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.read_messages
    ADD CONSTRAINT read_messages_pkey PRIMARY KEY (read_message_id);


--
-- Name: redirections redirections_path_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.redirections
    ADD CONSTRAINT redirections_path_key UNIQUE (path);


--
-- Name: redirections redirections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.redirections
    ADD CONSTRAINT redirections_pkey PRIMARY KEY (redirection_id);


--
-- Name: scores scores_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.scores
    ADD CONSTRAINT scores_pkey PRIMARY KEY (score_id);


--
-- Name: search_documents search_documents_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_documents
    ADD CONSTRAINT search_documents_pkey PRIMARY KEY (search_document_id);


--
-- Name: search_documents search_documents_url_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_documents
    ADD CONSTRAINT search_documents_url_key UNIQUE (url);


--
-- Name: search_sections search_sections_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_sections
    ADD CONSTRAINT search_sections_name_key UNIQUE (name);


--
-- Name: search_sections search_sections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_sections
    ADD CONSTRAINT search_sections_pkey PRIMARY KEY (search_section_id);


--
-- Name: settings settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.settings
    ADD CONSTRAINT settings_pkey PRIMARY KEY (setting_id);


--
-- Name: subscriptions subscriptions_message_id_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT subscriptions_message_id_user_id_key UNIQUE (message_id, user_id);


--
-- Name: subscriptions subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT subscriptions_pkey PRIMARY KEY (subscription_id);


--
-- Name: tag_synonyms tag_synonyms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tag_synonyms
    ADD CONSTRAINT tag_synonyms_pkey PRIMARY KEY (tag_synonym_id);


--
-- Name: tags tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags
    ADD CONSTRAINT tags_pkey PRIMARY KEY (tag_id);


--
-- Name: threads threads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.threads
    ADD CONSTRAINT threads_pkey PRIMARY KEY (thread_id);


--
-- Name: twitter_authorizations twitter_authorizations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.twitter_authorizations
    ADD CONSTRAINT twitter_authorizations_pkey PRIMARY KEY (twitter_authorization_id);


--
-- Name: twitter_authorizations twitter_authorizations_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.twitter_authorizations
    ADD CONSTRAINT twitter_authorizations_user_id_key UNIQUE (user_id);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- Name: votes votes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.votes
    ADD CONSTRAINT votes_pkey PRIMARY KEY (vote_id);


--
-- Name: advent_calendar_days_date_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX advent_calendar_days_date_index ON public.advent_calendar_days USING btree (date);


--
-- Name: badge_groups_lower_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX badge_groups_lower_idx ON public.badge_groups USING btree (lower(name));


--
-- Name: badges_badge_type_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX badges_badge_type_idx ON public.badges USING btree (badge_type) WHERE ((badge_type)::text <> 'custom'::text);


--
-- Name: cites_votes_cite_id_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX cites_votes_cite_id_user_id_idx ON public.cites_votes USING btree (cite_id, user_id);


--
-- Name: events_lower_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX events_lower_idx ON public.events USING btree (lower(name));


--
-- Name: forums_slug_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX forums_slug_idx ON public.forums USING btree (slug);


--
-- Name: index_media_on_filename; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_media_on_filename ON public.media USING btree (filename);


--
-- Name: invisible_threads_thread_id_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX invisible_threads_thread_id_user_id_idx ON public.invisible_threads USING btree (thread_id, user_id);


--
-- Name: messages_editor_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_editor_id_idx ON public.messages USING btree (editor_id);


--
-- Name: messages_forum_id_created_at_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_forum_id_created_at_idx ON public.messages USING btree (forum_id, created_at);


--
-- Name: messages_media_medium_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_media_medium_id_index ON public.messages_media USING btree (medium_id);


--
-- Name: messages_media_message_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_media_message_id_index ON public.messages_media USING btree (message_id);


--
-- Name: messages_parent_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_parent_id_idx ON public.messages USING btree (parent_id);


--
-- Name: messages_tags_message_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_tags_message_id_idx ON public.messages_tags USING btree (message_id);


--
-- Name: messages_tags_tag_id_message_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_tags_tag_id_message_id_idx ON public.messages_tags USING btree (tag_id, message_id);


--
-- Name: messages_thread_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_thread_id_idx ON public.messages USING btree (thread_id);


--
-- Name: messages_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX messages_user_id_idx ON public.messages USING btree (user_id);


--
-- Name: moderation_queue_message_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX moderation_queue_message_id_idx ON public.moderation_queue USING btree (message_id);


--
-- Name: notifications_recipient_id_oid_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX notifications_recipient_id_oid_idx ON public.notifications USING btree (recipient_id, oid);


--
-- Name: oban_beats_inserted_at_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_beats_inserted_at_index ON public.oban_beats USING btree (inserted_at);


--
-- Name: oban_jobs_args_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_jobs_args_index ON public.oban_jobs USING gin (args);


--
-- Name: oban_jobs_meta_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_jobs_meta_index ON public.oban_jobs USING gin (meta);


--
-- Name: oban_jobs_state_queue_priority_scheduled_at_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX oban_jobs_state_queue_priority_scheduled_at_id_index ON public.oban_jobs USING btree (state, queue, priority, scheduled_at, id);


--
-- Name: opened_closed_threads_thread_id_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX opened_closed_threads_thread_id_user_id_idx ON public.opened_closed_threads USING btree (thread_id, user_id);


--
-- Name: priv_messages_owner_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX priv_messages_owner_id_idx ON public.priv_messages USING btree (owner_id);


--
-- Name: priv_messages_recipient_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX priv_messages_recipient_id_idx ON public.priv_messages USING btree (recipient_id);


--
-- Name: priv_messages_sender_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX priv_messages_sender_id_idx ON public.priv_messages USING btree (sender_id);


--
-- Name: read_messages_message_id_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX read_messages_message_id_user_id_idx ON public.read_messages USING btree (message_id, user_id);


--
-- Name: read_messages_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX read_messages_user_id_idx ON public.read_messages USING btree (user_id);


--
-- Name: scores_user_id_message_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX scores_user_id_message_id_idx ON public.scores USING btree (user_id, message_id) WHERE (message_id IS NOT NULL);


--
-- Name: scores_user_id_vote_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX scores_user_id_vote_id_idx ON public.scores USING btree (user_id, vote_id) WHERE (vote_id IS NOT NULL);


--
-- Name: search_documents_author_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX search_documents_author_idx ON public.search_documents USING gin (ts_author);


--
-- Name: search_documents_content_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX search_documents_content_idx ON public.search_documents USING gin (ts_content);


--
-- Name: search_documents_document_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX search_documents_document_created_idx ON public.search_documents USING btree (document_created);


--
-- Name: search_documents_document_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX search_documents_document_idx ON public.search_documents USING gin (ts_document);


--
-- Name: search_documents_reference_id_search_section_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX search_documents_reference_id_search_section_id_index ON public.search_documents USING btree (reference_id, search_section_id);


--
-- Name: search_documents_tags_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX search_documents_tags_idx ON public.search_documents USING gin (tags);


--
-- Name: search_documents_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX search_documents_user_id_idx ON public.search_documents USING btree (user_id);


--
-- Name: settings_forum_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX settings_forum_id_idx ON public.settings USING btree (forum_id);


--
-- Name: settings_forum_id_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX settings_forum_id_user_id_idx ON public.settings USING btree (forum_id, user_id);


--
-- Name: settings_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX settings_user_id_idx ON public.settings USING btree (user_id);


--
-- Name: tag_synonyms_lower_synonym_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX tag_synonyms_lower_synonym_index ON public.tag_synonyms USING btree (lower((synonym)::text));


--
-- Name: tag_synonyms_synonym_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX tag_synonyms_synonym_idx ON public.tag_synonyms USING btree (synonym);


--
-- Name: tag_synonyms_tag_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX tag_synonyms_tag_id_idx ON public.tag_synonyms USING btree (tag_id);


--
-- Name: tags_lower_tag_name_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX tags_lower_tag_name_index ON public.tags USING btree (lower((tag_name)::text));


--
-- Name: threads_archived_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX threads_archived_idx ON public.threads USING btree (archived);


--
-- Name: threads_created_at_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX threads_created_at_idx ON public.threads USING btree (created_at);


--
-- Name: threads_forum_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX threads_forum_id_idx ON public.threads USING btree (forum_id);


--
-- Name: threads_message_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX threads_message_id_idx ON public.threads USING btree (message_id);


--
-- Name: threads_slug_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX threads_slug_idx ON public.threads USING btree (slug);


--
-- Name: threads_tid_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX threads_tid_idx ON public.threads USING btree (tid);


--
-- Name: users_authentication_token_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX users_authentication_token_idx ON public.users USING btree (authentication_token);


--
-- Name: users_confirmation_token_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX users_confirmation_token_idx ON public.users USING btree (confirmation_token);


--
-- Name: users_email_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX users_email_idx ON public.users USING btree (lower((email)::text));


--
-- Name: users_reset_password_token_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX users_reset_password_token_idx ON public.users USING btree (reset_password_token);


--
-- Name: users_username_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX users_username_idx ON public.users USING btree (lower((username)::text));


--
-- Name: votes_message_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX votes_message_id_index ON public.votes USING btree (message_id);


--
-- Name: votes_user_id_message_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX votes_user_id_message_id_idx ON public.votes USING btree (user_id, message_id);


--
-- Name: messages messages__cache_activity_delete_trg; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER messages__cache_activity_delete_trg AFTER DELETE ON public.messages FOR EACH ROW EXECUTE FUNCTION public.cache_user_activity_delete_trigger();


--
-- Name: messages messages__cache_activity_insert_update_trg; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER messages__cache_activity_insert_update_trg AFTER INSERT OR UPDATE ON public.messages FOR EACH ROW EXECUTE FUNCTION public.cache_user_activity_insert_update_trigger();


--
-- Name: messages messages__thread_set_latest_trigger_insert; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER messages__thread_set_latest_trigger_insert AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION public.messages__thread_set_latest_insert();


--
-- Name: messages messages__thread_set_latest_trigger_update; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER messages__thread_set_latest_trigger_update AFTER DELETE OR UPDATE ON public.messages FOR EACH ROW EXECUTE FUNCTION public.messages__thread_set_latest_update_delete();


--
-- Name: messages_tags messages_tags__count_delete_trigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER messages_tags__count_delete_trigger AFTER DELETE ON public.messages_tags FOR EACH ROW EXECUTE FUNCTION public.count_messages_tag_delete_trigger();


--
-- Name: messages_tags messages_tags__count_insert_trigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER messages_tags__count_insert_trigger AFTER INSERT ON public.messages_tags FOR EACH ROW EXECUTE FUNCTION public.count_messages_tag_insert_trigger();


--
-- Name: oban_jobs oban_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER oban_notify AFTER INSERT ON public.oban_jobs FOR EACH ROW EXECUTE FUNCTION public.oban_jobs_notify();


--
-- Name: scores scores__cache_scores_delete_trg; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER scores__cache_scores_delete_trg AFTER DELETE ON public.scores FOR EACH ROW EXECUTE FUNCTION public.cache_user_score_delete_trigger();


--
-- Name: scores scores__cache_scores_insert_trg; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER scores__cache_scores_insert_trg AFTER INSERT ON public.scores FOR EACH ROW EXECUTE FUNCTION public.cache_user_score_insert_trigger();


--
-- Name: scores scores__cache_scores_update_trg; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER scores__cache_scores_update_trg AFTER UPDATE ON public.scores FOR EACH ROW EXECUTE FUNCTION public.cache_user_score_update_trigger();


--
-- Name: search_documents search_documents__before_insert_trigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER search_documents__before_insert_trigger BEFORE INSERT ON public.search_documents FOR EACH ROW EXECUTE FUNCTION public.search_document_before_insert();


--
-- Name: search_documents search_documents__before_update_trigger; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER search_documents__before_update_trigger BEFORE UPDATE ON public.search_documents FOR EACH ROW EXECUTE FUNCTION public.search_document_before_insert();


--
-- Name: settings settings_unique_check_insert; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER settings_unique_check_insert BEFORE INSERT ON public.settings FOR EACH ROW EXECUTE FUNCTION public.settings_unique_check__insert();


--
-- Name: settings settings_unique_check_update; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER settings_unique_check_update BEFORE UPDATE ON public.settings FOR EACH ROW EXECUTE FUNCTION public.settings_unique_check__update();


--
-- Name: advent_calendar_days advent_calendar_days_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.advent_calendar_days
    ADD CONSTRAINT advent_calendar_days_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON DELETE SET NULL;


--
-- Name: attendees attendees_event_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.attendees
    ADD CONSTRAINT attendees_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(event_id);


--
-- Name: attendees attendees_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.attendees
    ADD CONSTRAINT attendees_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: auditing auditing_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditing
    ADD CONSTRAINT auditing_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: badges_badge_groups badges_badge_groups_badge_group_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges_badge_groups
    ADD CONSTRAINT badges_badge_groups_badge_group_id_fkey FOREIGN KEY (badge_group_id) REFERENCES public.badge_groups(badge_group_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: badges_badge_groups badges_badge_groups_badge_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges_badge_groups
    ADD CONSTRAINT badges_badge_groups_badge_id_fkey FOREIGN KEY (badge_id) REFERENCES public.badges(badge_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: badges_users badges_users_badge_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges_users
    ADD CONSTRAINT badges_users_badge_id_fkey FOREIGN KEY (badge_id) REFERENCES public.badges(badge_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: badges_users badges_users_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.badges_users
    ADD CONSTRAINT badges_users_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: cites cites_creator_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites
    ADD CONSTRAINT cites_creator_user_id_fkey FOREIGN KEY (creator_user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: cites cites_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites
    ADD CONSTRAINT cites_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: cites cites_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites
    ADD CONSTRAINT cites_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: cites_votes cites_votes_cite_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites_votes
    ADD CONSTRAINT cites_votes_cite_id_fkey FOREIGN KEY (cite_id) REFERENCES public.cites(cite_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: cites_votes cites_votes_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cites_votes
    ADD CONSTRAINT cites_votes_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: forum_stats forum_stats_forum_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forum_stats
    ADD CONSTRAINT forum_stats_forum_id_fkey FOREIGN KEY (forum_id) REFERENCES public.forums(forum_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: forums_groups_permissions forums_groups_permissions_forum_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forums_groups_permissions
    ADD CONSTRAINT forums_groups_permissions_forum_id_fkey FOREIGN KEY (forum_id) REFERENCES public.forums(forum_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: forums_groups_permissions forums_groups_permissions_group_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.forums_groups_permissions
    ADD CONSTRAINT forums_groups_permissions_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(group_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: groups_users groups_users_group_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.groups_users
    ADD CONSTRAINT groups_users_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(group_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: groups_users groups_users_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.groups_users
    ADD CONSTRAINT groups_users_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: interesting_messages interesting_messages_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.interesting_messages
    ADD CONSTRAINT interesting_messages_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: interesting_messages interesting_messages_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.interesting_messages
    ADD CONSTRAINT interesting_messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: invisible_threads invisible_threads_thread_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invisible_threads
    ADD CONSTRAINT invisible_threads_thread_id_fkey FOREIGN KEY (thread_id) REFERENCES public.threads(thread_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: invisible_threads invisible_threads_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.invisible_threads
    ADD CONSTRAINT invisible_threads_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: media media_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.media
    ADD CONSTRAINT media_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: message_versions message_versions_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_versions
    ADD CONSTRAINT message_versions_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: message_versions message_versions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_versions
    ADD CONSTRAINT message_versions_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: messages messages_editor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_editor_id_fkey FOREIGN KEY (editor_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: messages messages_forum_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_forum_id_fkey FOREIGN KEY (forum_id) REFERENCES public.forums(forum_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: messages_media messages_media_medium_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages_media
    ADD CONSTRAINT messages_media_medium_id_fkey FOREIGN KEY (medium_id) REFERENCES public.media(medium_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: messages_media messages_media_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages_media
    ADD CONSTRAINT messages_media_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: messages messages_parent_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: messages_tags messages_tags_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages_tags
    ADD CONSTRAINT messages_tags_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: messages_tags messages_tags_tag_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages_tags
    ADD CONSTRAINT messages_tags_tag_id_fkey FOREIGN KEY (tag_id) REFERENCES public.tags(tag_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: messages messages_thread_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_thread_id_fkey FOREIGN KEY (thread_id) REFERENCES public.threads(thread_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: messages messages_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: moderation_queue moderation_queue_closer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.moderation_queue
    ADD CONSTRAINT moderation_queue_closer_id_fkey FOREIGN KEY (closer_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: moderation_queue moderation_queue_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.moderation_queue
    ADD CONSTRAINT moderation_queue_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: notifications notifications_recipient_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.notifications
    ADD CONSTRAINT notifications_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: opened_closed_threads opened_closed_threads_thread_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opened_closed_threads
    ADD CONSTRAINT opened_closed_threads_thread_id_fkey FOREIGN KEY (thread_id) REFERENCES public.threads(thread_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: opened_closed_threads opened_closed_threads_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opened_closed_threads
    ADD CONSTRAINT opened_closed_threads_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: priv_messages priv_messages_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.priv_messages
    ADD CONSTRAINT priv_messages_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: priv_messages priv_messages_recipient_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.priv_messages
    ADD CONSTRAINT priv_messages_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: priv_messages priv_messages_sender_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.priv_messages
    ADD CONSTRAINT priv_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: read_messages read_messages_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.read_messages
    ADD CONSTRAINT read_messages_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: read_messages read_messages_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.read_messages
    ADD CONSTRAINT read_messages_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: scores scores_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.scores
    ADD CONSTRAINT scores_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: scores scores_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.scores
    ADD CONSTRAINT scores_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: scores scores_vote_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.scores
    ADD CONSTRAINT scores_vote_id_fkey FOREIGN KEY (vote_id) REFERENCES public.votes(vote_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: search_documents search_documents_forum_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_documents
    ADD CONSTRAINT search_documents_forum_id_fkey FOREIGN KEY (forum_id) REFERENCES public.forums(forum_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: search_documents search_documents_search_section_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_documents
    ADD CONSTRAINT search_documents_search_section_id_fkey FOREIGN KEY (search_section_id) REFERENCES public.search_sections(search_section_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: search_documents search_documents_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_documents
    ADD CONSTRAINT search_documents_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: search_sections search_sections_forum_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.search_sections
    ADD CONSTRAINT search_sections_forum_id_fkey FOREIGN KEY (forum_id) REFERENCES public.forums(forum_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: settings settings_forum_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.settings
    ADD CONSTRAINT settings_forum_id_fkey FOREIGN KEY (forum_id) REFERENCES public.forums(forum_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: settings settings_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.settings
    ADD CONSTRAINT settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: subscriptions subscriptions_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT subscriptions_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: subscriptions subscriptions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT subscriptions_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: tag_synonyms tag_synonyms_tag_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tag_synonyms
    ADD CONSTRAINT tag_synonyms_tag_id_fkey FOREIGN KEY (tag_id) REFERENCES public.tags(tag_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: threads threads_forum_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.threads
    ADD CONSTRAINT threads_forum_id_fkey FOREIGN KEY (forum_id) REFERENCES public.forums(forum_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: threads threads_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.threads
    ADD CONSTRAINT threads_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: twitter_authorizations twitter_authorizations_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.twitter_authorizations
    ADD CONSTRAINT twitter_authorizations_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: votes votes_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.votes
    ADD CONSTRAINT votes_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(message_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: votes votes_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.votes
    ADD CONSTRAINT votes_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--


END
$baseline$;
